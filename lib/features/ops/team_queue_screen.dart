import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'floor_screens.dart' show selectField;
import 'ops_kit.dart';

/// A new ticket nobody has accepted turns red after this many minutes.
const waitAlertMinutes = 5;

const _mainLabel = {'accept': 'Accept & start', 'ready': 'Mark ready', 'pick_up': 'Collect', 'serve': 'Served', 'reopen': 'Reopen'};
const _apiAction = {'accept': 'accept', 'ready': 'ready', 'pick_up': 'pick-up', 'serve': 'serve', 'reopen': 'reassign', 'decline': 'decline', 'reassign': 'reassign', 'override': 'override'};
const _declineReasons = {'out_of_stock': 'Out of stock', 'too_busy': 'Too busy', 'other': 'Other'};
const _overrideStages = {'new': 'New', 'preparing': 'Preparing', 'ready': 'Ready', 'served': 'Served', 'cancelled': 'Cancel this part'};

String _itemsText(Json t) => asJsonList(t['items']).map((i) => '${intOf(i['quantity'], 1)}× ${str(i['name'])}').join(' · ');

String _where(Json t) {
  final d = asJson(t['destination']);
  final kind = strOrNull(d['kind']) ?? 'table';
  if (kind == 'table') return '${str(d['label'])}${d['seat_number'] != null ? ' · ${tr('Seat')} ${d['seat_number']}' : ''} · ${tr('Dine-in')}';
  return '${kind == 'pickup' ? tr('Pickup') : tr('Delivery')} · ${tr('Order online')}';
}

int _minutesSince(Object? iso) {
  final at = dateOrNull(iso);
  return at == null ? 0 : DateTime.now().difference(at).inMinutes.clamp(0, 1 << 30);
}

String _clock(Object? iso) {
  final at = dateOrNull(iso);
  if (at == null) return '';
  final s = DateTime.now().difference(at).inSeconds.clamp(0, 1 << 30);
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}

(String, Tone, bool) _urgency(Json t) {
  final status = str(t['status']);
  switch (status) {
    case 'declined':
      return ('Declined', Tone.danger, false);
    case 'new':
      final waited = _minutesSince(t['created_at']);
      return waited >= waitAlertMinutes ? ('${tr('Waiting')} $waited min', Tone.danger, true) : ('New', Tone.warning, false);
    case 'preparing':
      return ('${tr('Preparing')} · ${_minutesSince(t['accepted_at'] ?? t['created_at'])} min', Tone.info, false);
    case 'picked_up':
      return ('Picked up', Tone.success, false);
    case 'served':
      return ('Served', Tone.neutral, false);
    default:
      return ('Ready · at counter', Tone.success, false);
  }
}

/// The website's Team inbox (VendorTeamQueuePage, `GET /vendor/team/queue`):
/// an action queue for everyone on the team. Each person sees the tickets
/// they can act on and acts right here; the buttons are the server's (`actions`).
class TeamQueueScreen extends ConsumerStatefulWidget {
  const TeamQueueScreen({super.key});

  @override
  ConsumerState<TeamQueueScreen> createState() => _TeamQueueScreenState();
}

class _TeamQueueScreenState extends ConsumerState<TeamQueueScreen> with OpsPage {
  String tab = 'all';
  Timer? _tick;

  @override
  Duration? get every => const Duration(seconds: 15);

  @override
  Future<Object?> fetch() => api.get('/vendor/team/queue');

  @override
  void initState() {
    super.initState();
    // The waiting clocks tick every second, like the website.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<bool> _act(Json ticket, String action, [Map<String, dynamic> body = const {}]) async {
    if (busy.isNotEmpty) return false;
    setState(() => busy = str(ticket['id']));
    try {
      await api.patch(
        '/vendor/team/tickets/${Uri.encodeComponent(str(ticket['order_id']))}/${Uri.encodeComponent(str(ticket['id']))}/${_apiAction[action]}',
        data: body,
      );
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      // Someone else got there first: say who; the next load takes the card away.
      if (e.code == 'TICKET_ALREADY_ACCEPTED' || e.code == 'TICKET_ALREADY_DECLINED') {
        showSuccess(context, e.message);
      } else {
        await reportFailure(context, e);
      }
      return false;
    } catch (e) {
      if (mounted) await reportFailure(context, e);
      return false;
    } finally {
      if (mounted) setState(() => busy = '');
      await load(silent: true);
    }
  }

  Future<void> _decline(Json ticket) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DeclineSheet(ticket: ticket),
    );
    if (body != null) await _act(ticket, 'decline', body);
  }

  Future<void> _manage(Json ticket) async {
    final picked = await showModalBottomSheet<(String, Map<String, dynamic>)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ManageSheet(ticket: ticket, canStaff: ws.canIn('staff.view')),
    );
    if (picked != null) await _act(ticket, picked.$1, picked.$2);
  }

  @override
  Widget build(BuildContext context) {
    final counts = asJson(data?['counts']);
    final groups = asJson(data?['groups']);
    List<Json> g(String key) => asJsonList(groups[key]);
    bool needsNow(Json t) {
      final actions = stringList(t['actions']);
      return t['status'] == 'new' || t['status'] == 'declined' || actions.contains('pick_up') || actions.contains('serve');
    }

    final sections = switch (tab) {
      'new' => [('To accept', g('new'), true, false)],
      'preparing' => [('Preparing', g('preparing'), false, false)],
      'ready' => [('Ready at counter', g('ready'), false, false)],
      'done' => [('Done today', g('done'), false, false)],
      _ => [
          ('Needs you now', [...g('new'), ...g('declined'), ...g('ready').where(needsNow)], true, true),
          ('Preparing', g('preparing'), false, false),
          ('Ready at counter', g('ready').where((t) => !needsNow(t)).toList(), false, false),
        ],
    };
    final tabs = {'all': ('All open', intOf(counts['open'])), 'new': ('To accept', intOf(counts['new'])), 'preparing': ('Preparing', intOf(counts['preparing'])), 'ready': ('Ready at counter', intOf(counts['ready'])), 'done': ('Done today', 0)};
    return Scaffold(
      appBar: AppBar(title: const Text('Team queue')),
      body: body(header: [
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final e in tabs.entries)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(e.value.$2 > 0 ? '${tr(e.value.$1)} · ${e.value.$2}' : e.value.$1),
                  selected: tab == e.key,
                  onSelected: (_) => setState(() => tab = e.key),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
      ], (json) {
        if (sections.every((s) => s.$2.isEmpty)) {
          return [
            tab == 'done'
                ? const EmptyState(icon: Icons.inbox_outlined, title: 'Nothing finished yet today', message: 'Served tickets show here.')
                : const EmptyState(icon: Icons.inbox_outlined, title: 'All clear', message: 'New tickets for you appear here as soon as they arrive.'),
          ];
        }
        return [
          for (final s in sections)
            if (s.$2.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 8),
                child: Row(children: [
                  if (s.$4) ...[Icon(Icons.circle, size: 10, color: toneColors(context, Tone.warning).foreground), const SizedBox(width: 6)],
                  Text(tr(s.$1).toUpperCase(), style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                ]),
              ),
              for (final t in s.$2) Padding(padding: const EdgeInsets.only(bottom: 10), child: _ticket(t, big: s.$3)),
            ],
        ];
      }),
    );
  }

  Widget _ticket(Json t, {required bool big}) {
    final u = _urgency(t);
    final actions = stringList(t['actions']);
    final main = actions.where(_mainLabel.containsKey).firstOrNull;
    final mine = busy == str(t['id']);
    final small = Theme.of(context).textTheme.bodySmall;
    final others = asJsonList(t['other_parts']).where((p) => p['status'] != 'served').map((p) => str(p['department_name'])).toList();
    final declined = t['declined'] is Map ? asJson(t['declined']) : null;
    final dest = asJson(t['destination']);
    final waiter = asJson(t['waiter']);
    final me = str(asJson(ws.raw['actor'])['name']);
    final who = switch (str(t['status'])) {
      'preparing' => strOrNull(t['accepted_by']) == null ? null : (t['accepted_by'] == me ? tr('Accepted by you') : '${tr('Accepted by')} ${t['accepted_by']}'),
      'picked_up' => '${tr('Picked up')}${strOrNull(t['picked_up_by']) != null ? ' ${tr('by')} ${t['picked_up_by']}' : ''}',
      'served' => '${tr('Served')}${t['served_at'] != null ? ' ${whenLabel(t['served_at'])}' : ''}',
      _ => strOrNull(waiter['name']) != null ? '${tr('Waiter')}: ${waiter['name']}' : tr('Waiter notified'),
    };
    final c = toneColors(context, u.$2);
    final buttons = Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.end, children: [
      if (actions.contains('override') || actions.contains('reassign')) OutlinedButton(onPressed: busy.isNotEmpty ? null : () => _manage(t), child: const Text('Manage')),
      if (actions.contains('decline')) OutlinedButton(onPressed: busy.isNotEmpty ? null : () => _decline(t), child: const Text('Decline')),
      if (main != null)
        FilledButton(
          onPressed: busy.isNotEmpty ? null : () => _act(t, main),
          child: mine ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Text(_mainLabel[main]!),
        ),
    ]);
    return AppCard(
      borderColor: c.foreground.withValues(alpha: 0.5),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          StatusChip(label: u.$1, tone: u.$2, dense: true),
          const SizedBox(width: 8),
          Expanded(child: Text(dest['kind'] == 'table' && !big ? str(dest['label']) : _where(t), style: const TextStyle(fontWeight: FontWeight.w800), maxLines: 2, overflow: TextOverflow.ellipsis)),
          if (big) ...[
            Icon(Icons.schedule, size: 14, color: u.$3 ? c.foreground : null),
            const SizedBox(width: 2),
            Text(_clock(t['created_at']), style: TextStyle(fontWeight: FontWeight.w700, color: u.$3 ? c.foreground : null, fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ]),
        if (big)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              [
                str(t['order_number']),
                if (strOrNull(waiter['name']) != null) '${tr('Waiter')}: ${waiter['name']}',
                if (dest['kind'] != 'table' && dest['at'] != null) '${dest['kind'] == 'pickup' ? tr('Pickup') : tr('Delivery')} ${whenLabel(dest['at'])}',
                if (strOrNull(asJson(t['department'])['name']) != null) str(asJson(t['department'])['name']),
              ].where((s) => s.isNotEmpty).join(' · '),
              style: small,
            ),
          ),
        const SizedBox(height: 6),
        Text(_itemsText(t), style: big ? Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900) : const TextStyle(fontWeight: FontWeight.w800)),
        if (big)
          for (final i in asJsonList(t['items']))
            if (stringList(i['options']).isNotEmpty || strOrNull(i['note']) != null)
              Text('${str(i['name'])}: ${[...stringList(i['options']), if (strOrNull(i['note']) != null) str(i['note'])].join(', ')}', style: small),
        if (big && strOrNull(t['note']) != null) Padding(padding: const EdgeInsets.only(top: 6), child: Note('${tr('Note')}: ${t['note']}')),
        if (declined != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Note(
              '${tr('Declined')}${strOrNull(declined['by']) != null ? ' ${tr('by')} ${declined['by']}' : ''}: ${str(declined['reason_label'])}${strOrNull(declined['note']) != null ? ' — ${declined['note']}' : ''}',
              tone: Tone.danger,
            ),
          ),
        if (big && others.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 6), child: Note('${tr('The rest of this order goes to')} ${others.join(', ')} — ${tr('you only see your part')}', tone: Tone.neutral)),
        if (!big && who != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(who, style: small)),
        const SizedBox(height: 8),
        buttons,
      ]),
    );
  }
}

class _DeclineSheet extends StatefulWidget {
  const _DeclineSheet({required this.ticket});
  final Json ticket;

  @override
  State<_DeclineSheet> createState() => _DeclineSheetState();
}

class _DeclineSheetState extends State<_DeclineSheet> {
  String reason = '';
  final note = TextEditingController();

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final needNote = reason == 'other' && note.text.trim().isEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${tr('Decline')} · ${_itemsText(widget.ticket)}', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        const Text("Your manager is told right away, so the order doesn't get stuck."),
        const SizedBox(height: 10),
        RadioGroup<String>(
          groupValue: reason,
          onChanged: (v) => setState(() => reason = v ?? ''),
          child: Column(children: [
            for (final e in _declineReasons.entries) RadioListTile<String>(value: e.key, title: Text(e.value), contentPadding: EdgeInsets.zero),
          ]),
        ),
        TextField(
          controller: note,
          maxLength: 200,
          minLines: 1,
          maxLines: 3,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(hintText: trn(reason == 'other' ? 'What is the problem? (needed)' : 'Anything to add? (optional)')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: toneColors(context, Tone.danger).foreground),
          onPressed: reason.isEmpty || needNote ? null : () => Navigator.pop(context, <String, dynamic>{'reason': reason, if (note.text.trim().isNotEmpty) 'note': note.text.trim()}),
          child: const Text('Decline and tell the manager'),
        ),
      ]),
    );
  }
}

class _ManageSheet extends ConsumerStatefulWidget {
  const _ManageSheet({required this.ticket, required this.canStaff});
  final Json ticket;
  final bool canStaff;

  @override
  ConsumerState<_ManageSheet> createState() => _ManageSheetState();
}

class _ManageSheetState extends ConsumerState<_ManageSheet> {
  List<Json> staff = const [];
  String staffId = '';
  final note = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.canStaff) {
      ref.read(apiClientProvider).get('/vendor/staff').then((r) {
        if (mounted) setState(() => staff = asJsonList(asJson(r)['staff']).where((s) => s['is_active'] != false).toList());
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final actions = stringList(widget.ticket['actions']);
    String? n() => note.text.trim().isEmpty ? null : note.text.trim();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${tr('Manage')} · ${str(widget.ticket['code'])}', style: Theme.of(context).textTheme.titleMedium),
        Text('${_where(widget.ticket)} · ${_itemsText(widget.ticket)}', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        if (actions.contains('override')) ...[
          Text(tr('Move to').toUpperCase(), style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in _overrideStages.entries)
              if (e.key != widget.ticket['status'])
                OutlinedButton(
                  style: e.key == 'cancelled' ? OutlinedButton.styleFrom(foregroundColor: toneColors(context, Tone.danger).foreground) : null,
                  onPressed: () => Navigator.pop(context, ('override', <String, dynamic>{'status': e.key, if (n() != null) 'note': n()})),
                  child: Text(e.value),
                ),
          ]),
          const SizedBox(height: 12),
        ],
        if (actions.contains('reassign') && staff.isNotEmpty) ...[
          selectField<String>('Give it to…', staffId.isEmpty ? null : staffId, {for (final s in staff) str(s['id']): str(s['name'])}, (v) => setState(() => staffId = v ?? '')),
          const SizedBox(height: 8),
          FilledButton(onPressed: staffId.isEmpty ? null : () => Navigator.pop(context, ('reassign', <String, dynamic>{'staff_id': staffId})), child: const Text('Assign')),
          const SizedBox(height: 12),
        ],
        TextField(controller: note, maxLength: 200, decoration: InputDecoration(hintText: trn('Note for the record (optional)'))),
      ]),
    );
  }
}
