import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../state/admin_session.dart';
import '../../ui/format.dart';
import '../../ui/query.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// PARTNERSHIPS: host applications, host events to verify and host payouts.
/// The website's AdminHostsPage, one for one: the same three lists and the
/// same actions (approve / reject / suspend, verify attendance, mark a payout
/// paid or failed). The server decides amounts and statuses.
class PartnershipsPage extends StatefulWidget {
  const PartnershipsPage({super.key});

  @override
  State<PartnershipsPage> createState() => _PartnershipsPageState();
}

class _PartnershipsPageState extends State<PartnershipsPage> {
  late final session = context.read<AdminSession>();
  Object? error;
  late final hosts = Query<Json>(() async => jmap(await session.api.listHosts()), client: session.client);
  late final events = Query<Json>(() async => jmap(await session.api.listHostEvents()), client: session.client);
  late final withdrawals = Query<Json>(() async => jmap(await session.api.listHostWithdrawals()), client: session.client);

  @override
  void dispose() {
    hosts.dispose();
    events.dispose();
    withdrawals.dispose();
    super.dispose();
  }

  Future<void> _refresh() => Future.wait([hosts.load(), events.load(), withdrawals.load()]);

  Future<void> _run(Future<dynamic> Function() action) async {
    try {
      await action();
      if (mounted) setState(() => error = null);
      await _refresh();
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  /// A one-field dialog. Returns null when cancelled.
  Future<String?> _ask(String title, {String hint = '', String initial = '', bool required = false, String requiredText = '', TextInputType? keyboard}) async {
    final field = TextEditingController(text: initial);
    String problem = '';
    final answer = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setLocal) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: field,
            autofocus: true,
            keyboardType: keyboard,
            maxLines: keyboard == null ? 3 : 1,
            decoration: InputDecoration(hintText: hint.isEmpty ? null : trn(hint), errorText: problem.isEmpty ? null : trn(problem)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Back')),
            FilledButton(
              onPressed: () {
                if (required && field.text.trim().isEmpty) {
                  setLocal(() => problem = requiredText);
                  return;
                }
                Navigator.pop(dialogContext, field.text.trim());
              },
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
    // Not disposed here: the dialog still reads it while it animates closed.
    return answer;
  }

  Future<void> _setStatus(Json host, String status) async {
    var reason = '';
    if (status == 'rejected' || status == 'suspended') {
      final answer = await _ask(
        status == 'rejected' ? 'Why is this application not approved? The applicant sees this.' : 'Why is this host paused?',
        required: status == 'rejected',
        requiredText: 'Write a reason so the applicant knows what to fix.',
      );
      if (answer == null) return;
      reason = answer;
    }
    await _run(() => session.api.setHostStatus(jstr(host['id']), {'status': status, 'reason': reason}));
  }

  Future<void> _verify(Json event) async {
    final answer = await _ask(
      'Confirm actual attendance:',
      initial: jstr(event['actual_attendance'] ?? event['expected_attendance']),
      keyboard: TextInputType.number,
    );
    if (answer == null) return;
    final count = int.tryParse(answer);
    if (count == null || count < 0) {
      setState(() => error = 'Attendance must be a whole number of zero or more.');
      return;
    }
    await _run(() => session.api.verifyHostEvent(jstr(event['id']), {'actual_attendance': count}));
  }

  Future<void> _payout(Json withdrawal, String status) async {
    final answer = await _ask(status == 'completed' ? 'Payment reference (optional):' : 'Reason for failure:');
    if (answer == null) return;
    await _run(() => session.api.setHostWithdrawalStatus(
          jstr(withdrawal['id']),
          status == 'completed' ? {'status': status, 'reference': answer} : {'status': status, 'reason': answer},
        ));
  }

  String _cap(String value) => value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1).replaceAll('_', ' ')}';

  Widget _row({required String title, required String line, required String status, List<Widget> actions = const []}) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text)),
        const SizedBox(height: 2),
        Text(line, style: TextStyle(fontSize: 12, color: p.muted)),
        const SizedBox(height: 2),
        Text(status, style: TextStyle(fontSize: 12, color: p.muted)),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: actions),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final writable = session.can('hosts:write');
    return PageBody(onRefresh: _refresh, children: [
      const PageHeader(title: 'Hosts & events', description: 'Review host applications, verify completed events and process host payouts.'),
      if (error != null) ErrorNote(error: error),
      SectionCard(
        title: 'Host applications',
        child: QueryView<Json>(
          query: hosts,
          builder: (context, data) {
            final list = jlist(data['hosts']);
            if (list.isEmpty) return const EmptyState(icon: Icons.handshake_outlined, title: 'No host applications.');
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final host in list)
                _row(
                  title: jstr(host['name']),
                  line: '${jstr(host['phone'])} · ${jstr(host['location']).isEmpty ? trn('Location not provided') : jstr(host['location'])}',
                  status: '${_cap(jstr(host['status']))}${jstr(host['rejection_reason']).isEmpty ? '' : ' · ${jstr(host['rejection_reason'])}'}',
                  actions: [
                    if (writable && host['status'] != 'approved') SmallButton('Approve', onPressed: () => _setStatus(host, 'approved')),
                    if (writable && host['status'] == 'pending') SmallButton('Reject', danger: true, onPressed: () => _setStatus(host, 'rejected')),
                    if (writable && host['status'] == 'approved') SmallButton('Suspend', danger: true, onPressed: () => _setStatus(host, 'suspended')),
                  ],
                ),
            ]);
          },
        ),
      ),
      SectionCard(
        title: 'Event verification',
        child: QueryView<Json>(
          query: events,
          builder: (context, data) {
            final list = jlist(data['events']);
            if (list.isEmpty) return const EmptyState(icon: Icons.event_outlined, title: 'No host events.');
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final event in list)
                _row(
                  title: jstr(event['title']),
                  line:
                      '${jstr(event['host_name']).isEmpty ? trn('Host') : jstr(event['host_name'])} at ${jstr(event['vendor_name']).isEmpty ? trn('restaurant') : jstr(event['vendor_name'])} · ${formatDate(event['scheduled_for'])} · ${trn('expected')} ${jstr(event['expected_attendance'])} ${trn('guests')}',
                  status: '${_cap(jstr(event['status']))}${event['actual_attendance'] != null ? ' · ${trn('actual')} ${jstr(event['actual_attendance'])}' : ''}',
                  actions: [
                    if (writable && event['status'] == 'completed_pending_verification') SmallButton('Verify completion', onPressed: () => _verify(event)),
                  ],
                ),
            ]);
          },
        ),
      ),
      SectionCard(
        title: 'Host withdrawals',
        child: QueryView<Json>(
          query: withdrawals,
          builder: (context, data) {
            final list = jlist(data['withdrawals']);
            if (list.isEmpty) return const EmptyState(icon: Icons.payments_outlined, title: 'No host withdrawals.');
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final w in list)
                _row(
                  title:
                      '${jstr(w['host_name']).isEmpty ? trn('Host') : jstr(w['host_name'])} · ${formatRwf(w['amount_rwf'])} · ${w['method'] == 'mobile_money' ? trn('Mobile money') : jstr(w['method'])}',
                  line:
                      '${jstr(w['account_name']).isEmpty ? trn('Account name not provided') : jstr(w['account_name'])} · ${jstr(w['account_number']).isEmpty ? trn('No account number') : jstr(w['account_number'])}',
                  status: '${_cap(jstr(w['status']))} · ${formatDate(w['created_at'])}',
                  actions: [
                    if (writable && w['status'] == 'processing') SmallButton('Mark paid', onPressed: () => _payout(w, 'completed')),
                    if (writable && w['status'] == 'processing') SmallButton('Fail payout', danger: true, onPressed: () => _payout(w, 'failed')),
                  ],
                ),
            ]);
          },
        ),
      ),
    ]);
  }
}
