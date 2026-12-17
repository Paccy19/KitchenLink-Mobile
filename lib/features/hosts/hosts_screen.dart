import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/feedback.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';

/// Hosts & partnerships (the website's VendorHostsPage, `/vendor/host/*`):
/// invite approved hosts, answer their requests, approve their events, and see
/// what hosts earned from this business (paid from its KitchenLink balance).
/// Kitchen administrators only, like the website.
final hostPartnershipsProvider = FutureProvider.autoDispose<List<Json>>(
  (ref) async => asJsonList(asJson(await ref.read(apiClientProvider).get('/vendor/host/partners'))['partnerships']),
);
final hostEventsProvider = FutureProvider.autoDispose<List<Json>>(
  (ref) async => asJsonList(asJson(await ref.read(apiClientProvider).get('/vendor/host/events'))['events']),
);
final hostEarningsProvider = FutureProvider.autoDispose<Json>(
  (ref) async => asJson(await ref.read(apiClientProvider).get('/vendor/host/earnings')),
);

const _partnerStatus = {
  'pending_host': 'Waiting for the host',
  'pending_vendor': 'Wants to partner with you',
  'active': 'Active',
  'rejected': 'Declined',
  'cancelled': 'Ended',
  'suspended': 'Paused',
};
const _eventStatus = {
  'proposed': 'Sent',
  'pending_restaurant_approval': 'Waiting for you',
  'approved': 'Approved',
  'scheduled': 'Scheduled',
  'completed_pending_verification': 'Done · KitchenLink is checking',
  'verified': 'Verified',
  'cancelled': 'Cancelled',
  'disputed': 'Under review',
};
const _earningStatus = {
  'pending': 'Order not finished yet',
  'available': 'Owed to the host',
  'paid': 'Paid to the host',
  'reversed': 'Reversed (refund)',
  'approved': 'Approved',
  'disputed': 'Under review',
};

class HostsScreen extends ConsumerStatefulWidget {
  const HostsScreen({super.key});

  @override
  ConsumerState<HostsScreen> createState() => _HostsScreenState();
}

class _HostsScreenState extends ConsumerState<HostsScreen> {
  final _search = TextEditingController();
  final _referralAmount = TextEditingController(text: '10');
  final _eventAmount = TextEditingController(text: '0');
  String _referralType = 'percent';
  String _eventType = 'none';
  List<Json>? _candidates;
  bool _searching = false;
  bool _busy = false;

  @override
  void dispose() {
    _search.dispose();
    _referralAmount.dispose();
    _eventAmount.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(hostPartnershipsProvider);
    ref.invalidate(hostEventsProvider);
    ref.invalidate(hostEarningsProvider);
  }

  Future<void> _act(Future<Object?> Function() call, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await runAction(context, call, success: done);
    if (mounted) setState(() => _busy = false);
    if (ok != null) _refresh();
  }

  Future<void> _find() async {
    final query = _search.text.trim();
    if (query.length < 2) return;
    setState(() => _searching = true);
    final result = await runAction(context, () => ref.read(apiClientProvider).get('/vendor/host/candidates', query: {'search': query}));
    if (!mounted) return;
    setState(() {
      _searching = false;
      _candidates = result == null ? _candidates : asJsonList(asJson(result)['hosts']);
    });
  }

  Future<void> _invite(Json host) => _act(
        () => ref.read(apiClientProvider).post('/vendor/host/partners/${Uri.encodeComponent(str(host['id']))}/invite', data: {
          'referral_type': _referralType,
          'referral_amount': num.tryParse(_referralAmount.text.trim()) ?? 0,
          'event_type': _eventType,
          'event_amount': num.tryParse(_eventAmount.text.trim()) ?? 0,
        }),
        tr('Invitation sent.'),
      );

  Future<void> _decline(Json partnership) async {
    final name = str(partnership['host_name']).isEmpty ? 'this host' : str(partnership['host_name']);
    if (!await confirm(context, title: 'Decline', message: 'Decline $name?', confirmLabel: 'Decline', destructive: true)) return;
    await _act(() => ref.read(apiClientProvider).post('/vendor/host/partners/${Uri.encodeComponent(str(partnership['id']))}/decline', data: {}), tr('Declined.'));
  }

  Future<void> _event(Json event, String action) async {
    final id = Uri.encodeComponent(str(event['id']));
    if (action != 'complete') {
      final yes = await confirm(
        context,
        title: action == 'approve' ? 'Approve' : 'Reject',
        message: '${action == 'approve' ? 'Approve' : 'Reject'} "${str(event['title'])}"?',
        confirmLabel: action == 'approve' ? 'Approve' : 'Reject',
        destructive: action != 'approve',
      );
      if (!yes) return;
      await _act(() => ref.read(apiClientProvider).post('/vendor/host/events/$id/$action', data: {}), tr('Saved.'));
      return;
    }
    final attendance = await _askAttendance(intOf(event['expected_attendance']));
    if (attendance == null) return;
    await _act(
      () => ref.read(apiClientProvider).post('/vendor/host/events/$id/complete', data: {'actual_attendance': attendance}),
      tr('Saved.'),
    );
  }

  Future<int?> _askAttendance(int expected) async {
    final controller = TextEditingController(text: '$expected');
    final value = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Actual attendance:'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, int.tryParse(controller.text.trim())), child: const Text('Report complete')),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final partnerships = ref.watch(hostPartnershipsProvider);
    final events = ref.watch(hostEventsProvider);
    final earnings = ref.watch(hostEarningsProvider);
    final small = theme.textTheme.bodySmall;

    Widget loading(AsyncValue<Object?> value, List<Widget> Function() data, VoidCallback retry) => value.when(
          loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => ErrorState(error: e, onRetry: retry),
          data: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: data()),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Hosts & partnerships')),
      body: RefreshIndicator(
        onRefresh: () async => _refresh(),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          // What hosts earned from this business, paid from its balance.
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('What hosts earned from you', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text('Hosts are paid from your KitchenLink balance when they earn. If it is short, the rest comes from your next earnings.', style: small),
              const SizedBox(height: 10),
              loading(earnings, () {
                final json = earnings.value ?? const <String, dynamic>{};
                final summary = asJson(json['summary']);
                Widget stat(String label, Object? amount) => Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.all(3),
                        decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(label, style: small),
                          Text(formatRwf(_num(amount)), style: const TextStyle(fontWeight: FontWeight.w900)),
                        ]),
                      ),
                    );
                final rows = asJsonList(json['earnings']);
                return [
                  Row(children: [stat('Paid from your balance', summary['paid_from_balance_rwf']), stat('Still to pay', summary['owed_rwf'])]),
                  Row(children: [
                    stat('Customers hosts sent (${intOf(summary['referral_count'])})', summary['referral_rwf']),
                    stat('Events (${intOf(summary['events_count'])})', summary['events_rwf']),
                  ]),
                  const SizedBox(height: 6),
                  if (rows.isEmpty) Text('No host earnings yet.', style: small),
                  for (final earning in rows.take(50))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '${str(earning['host_name']).isEmpty ? 'Host' : str(earning['host_name'])} · '
                        '${tr(str(earning['source_type']) == 'customer_referral' ? 'Customer sent' : 'Event')} · '
                        '${formatRwf(_num(earning['amount_rwf']))} · ${tr(_earningStatus[str(earning['status'])] ?? str(earning['status']))}',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                ];
              }, () => ref.invalidate(hostEarningsProvider)),
            ]),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Partnership requests', style: theme.textTheme.titleMedium),
              loading(partnerships, () {
                final list = partnerships.value ?? const <Json>[];
                if (list.isEmpty) return [Padding(padding: const EdgeInsets.only(top: 8), child: Text('No partnerships yet.', style: small))];
                return [
                  for (final p in list)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text(str(p['host_name']).isEmpty ? 'Host' : str(p['host_name']), style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text(
                          '${tr(_partnerStatus[str(p['status'])] ?? str(p['status']))} · ${_terms(asJson(p['terms']))}',
                          style: small,
                        ),
                        if (str(p['status']) == 'pending_vendor')
                          Row(children: [
                            FilledButton(
                              onPressed: _busy
                                  ? null
                                  : () => _act(
                                        () => ref.read(apiClientProvider).post('/vendor/host/partners/${Uri.encodeComponent(str(p['id']))}/accept', data: {}),
                                        tr('Partnership accepted.'),
                                      ),
                              child: const Text('Accept'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(onPressed: _busy ? null : () => _decline(p), child: const Text('Decline')),
                          ]),
                      ]),
                    ),
                ];
              }, () => ref.invalidate(hostPartnershipsProvider)),
            ]),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Host event proposals', style: theme.textTheme.titleMedium),
              loading(events, () {
                final list = events.value ?? const <Json>[];
                if (list.isEmpty) return [Padding(padding: const EdgeInsets.only(top: 8), child: Text('No host events.', style: small))];
                return [
                  for (final e in list)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text(str(e['title']), style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text(
                          '${str(e['host_name'])} · ${formatDateTime(dateOrNull(e['scheduled_for'])?.toLocal())} · '
                          '${intOf(e['expected_attendance'])} ${tr('expected')} · ${tr(_eventStatus[str(e['status'])] ?? str(e['status']))}',
                          style: small,
                        ),
                        if (str(e['status']) == 'pending_restaurant_approval')
                          Row(children: [
                            FilledButton(onPressed: _busy ? null : () => _event(e, 'approve'), child: const Text('Approve')),
                            const SizedBox(width: 8),
                            OutlinedButton(onPressed: _busy ? null : () => _event(e, 'reject'), child: const Text('Reject')),
                          ]),
                        if (str(e['status']) == 'approved' || str(e['status']) == 'scheduled')
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton(onPressed: _busy ? null : () => _event(e, 'complete'), child: const Text('Report complete')),
                          ),
                      ]),
                    ),
                ];
              }, () => ref.invalidate(hostEventsProvider)),
            ]),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Invite an approved host', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _referralType,
                decoration: InputDecoration(labelText: tr('Referral terms')),
                items: [
                  DropdownMenuItem(value: 'percent', child: Text('Percent')),
                  DropdownMenuItem(value: 'fixed', child: Text('Fixed RWF')),
                ],
                onChanged: (v) => setState(() => _referralType = v ?? 'percent'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _referralAmount,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: tr('Referral amount')),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _eventType,
                decoration: InputDecoration(labelText: tr('Event compensation')),
                items: [
                  DropdownMenuItem(value: 'none', child: Text('None')),
                  DropdownMenuItem(value: 'fixed', child: Text('Fixed')),
                  DropdownMenuItem(value: 'attendance', child: Text('Per attendee')),
                  DropdownMenuItem(value: 'percent', child: Text('Per attendee amount')),
                ],
                onChanged: (v) => setState(() => _eventType = v ?? 'none'),
              ),
              if (_eventType != 'none') ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _eventAmount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(labelText: tr('Event amount (RWF)')),
                ),
              ],
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _find(),
                    decoration: InputDecoration(hintText: tr('Search approved hosts')),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: _searching ? null : _find, child: const Text('Search')),
              ]),
              if (_searching) const Padding(padding: EdgeInsets.all(8), child: Text('Searching…')),
              for (final host in _candidates ?? const <Json>[])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(str(host['name'])),
                  subtitle: str(host['location']).isEmpty ? null : Text(str(host['location'])),
                  trailing: FilledButton(onPressed: _busy ? null : () => _invite(host), child: const Text('Invite')),
                ),
              if (_candidates != null && _candidates!.isEmpty && !_searching)
                Padding(padding: const EdgeInsets.only(top: 6), child: Text('No approved hosts found.', style: small)),
            ]),
          ),
        ]),
      ),
    );
  }

  String _terms(Json terms) => str(terms['referral_type']) == 'fixed'
      ? '${formatRwf(_num(terms['referral_amount']))} ${tr('per order')}'
      : '${_num(terms['referral_amount'])}% ${tr('of each order')}';
}

/// Whole RWF (or a percent) from the server; 0 when missing. Whole numbers
/// stay whole ("10%", not "10.0%").
num _num(Object? value) {
  final number = doubleOrNull(value) ?? 0;
  return number == number.roundToDouble() ? number.round() : number;
}
