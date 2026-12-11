import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/feedback.dart';
import 'module_common.dart';

/// GROCERIES: stocktakes (count, submit, someone else approves) and returns
/// (products brought back from a finished order, approved by someone else).
/// The website's StocktakesTab, ReturnsTab and ReturnForm (VendorStorePage).

const _stocktakeLabel = {'counting': 'Counting', 'submitted': 'Waiting for approval', 'approved': 'Approved', 'cancelled': 'Cancelled'};
const _stocktakeTone = {'counting': Tone.info, 'submitted': Tone.warning, 'approved': Tone.success, 'cancelled': Tone.neutral};

class StocktakesTab extends ConsumerStatefulWidget {
  const StocktakesTab({super.key});
  @override
  ConsumerState<StocktakesTab> createState() => _StocktakesTabState();
}

class _StocktakesTabState extends ConsumerState<StocktakesTab> {
  static const _key = '/vendor/store/stocktakes';
  bool _busy = false;

  Future<void> _open(String id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StocktakeScreen(id: id)));
    ref.invalidate(moduleGetProvider(_key));
  }

  Future<void> _start() async {
    setState(() => _busy = true);
    final st = await runAction(context, () async => asJson(await ref.read(apiClientProvider).post(_key, data: {})));
    if (!mounted) return;
    setState(() => _busy = false);
    if (st != null) _open(str(st['id']));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = ref.watch(moduleGetProvider(_key));
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(moduleGetProvider(_key)),
      child: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(moduleGetProvider(_key))),
        data: (json) {
          final rows = asJsonList(json['stocktakes']);
          final open = rows.any((r) => const ['counting', 'submitted'].contains(r['status']));
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
            if (!open) ...[
              FilledButton.icon(onPressed: _busy ? null : _start, icon: const Icon(Icons.fact_check_outlined), label: const Text('Start a stocktake')),
              const SizedBox(height: 6),
              Text('Count everything in the shop, including orders packed but not collected yet. Stock changes only when someone approves the count.', style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
            ],
            if (rows.isEmpty) const SizedBox(height: 240, child: EmptyState(icon: Icons.fact_check_outlined, title: 'No stocktakes yet')),
            for (final st in rows) ...[
              AppCard(
                onTap: () => _open(str(st['id'])),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(str(st['number']), style: theme.textTheme.titleMedium),
                      Text(
                        '${intOf(asJson(st['summary'])['counted'])} of ${intOf(asJson(st['summary'])['lines'])} counted · ${intOf(asJson(st['summary'])['with_difference'])} differ',
                        style: theme.textTheme.bodySmall,
                      ),
                    ]),
                  ),
                  StatusChip(label: _stocktakeLabel[str(st['status'])] ?? str(st['status']), tone: _stocktakeTone[str(st['status'])] ?? Tone.neutral, dense: true),
                ]),
              ),
              const SizedBox(height: 10),
            ],
          ]);
        },
      ),
    );
  }
}

class StocktakeScreen extends ConsumerStatefulWidget {
  const StocktakeScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<StocktakeScreen> createState() => _StocktakeScreenState();
}

class _StocktakeScreenState extends ConsumerState<StocktakeScreen> {
  final Map<String, TextEditingController> _counts = {};
  final Set<String> _changed = {};
  String _filter = '';
  bool _busy = false;

  String get _key => '/vendor/store/stocktakes/${widget.id}';

  @override
  void dispose() {
    for (final c in _counts.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_changed.isEmpty) return;
    final counts = [
      for (final id in _changed) {'line_id': id, 'counted': _counts[id]!.text.trim().isEmpty ? null : int.tryParse(_counts[id]!.text.trim())},
    ];
    await ref.read(apiClientProvider).patch('$_key/counts', data: {'counts': counts});
    _changed.clear();
  }

  Future<void> _act(Future<void> Function() fn) async {
    setState(() => _busy = true);
    await runAction(context, fn);
    if (!mounted) return;
    setState(() => _busy = false);
    ref.invalidate(moduleGetProvider(_key));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = ref.watch(moduleGetProvider(_key));
    return Scaffold(
      appBar: AppBar(title: Text(data.value == null ? 'Stocktake' : str(data.value!['number']))),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(moduleGetProvider(_key))),
        data: (st) {
          final canCount = boolOf(st['can_count']);
          final lines = asJsonList(st['lines']).where((l) => _filter.isEmpty || str(l['name']).toLowerCase().contains(_filter.toLowerCase())).toList();
          final summary = asJson(st['summary']);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              StatusChip(label: _stocktakeLabel[str(st['status'])] ?? '', tone: _stocktakeTone[str(st['status'])] ?? Tone.neutral, dense: true),
              StatusChip(label: '${intOf(summary['counted'])} of ${intOf(summary['lines'])} counted', dense: true),
              StatusChip(label: '${intOf(summary['with_difference'])} differ', tone: intOf(summary['with_difference']) > 0 ? Tone.warning : Tone.neutral, dense: true),
              if (summary['difference_value_rwf'] != null) StatusChip(label: '${formatRwf(intOf(summary['difference_value_rwf']))} at cost', dense: true),
            ]),
            if (str(st['returned_note']).isNotEmpty && st['status'] == 'counting')
              Padding(padding: const EdgeInsets.only(top: 8), child: Text('Sent back: ${str(st['returned_note'])}', style: theme.textTheme.bodyMedium?.copyWith(color: Colors.amber.shade900, fontWeight: FontWeight.w700))),
            const SizedBox(height: 10),
            TextField(decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: trn('Find a product')), onChanged: (v) => setState(() => _filter = v)),
            const SizedBox(height: 8),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(str(l['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('System: ${str(l['expected_label'])}', style: theme.textTheme.bodySmall),
                    ]),
                  ),
                  if (l['difference'] != null && !_changed.contains(str(l['id'])))
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(str(l['difference_label']), style: TextStyle(fontWeight: FontWeight.w800, color: intOf(l['difference']) == 0 ? Colors.green.shade700 : theme.colorScheme.error)),
                    ),
                  SizedBox(
                    width: 86,
                    child: canCount
                        ? TextField(
                            controller: _counts.putIfAbsent(str(l['id']), () => TextEditingController(text: l['counted'] == null ? '' : '${l['counted']}')),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(labelText: trn('Counted'), isDense: true),
                            onChanged: (_) => setState(() => _changed.add(str(l['id']))),
                          )
                        : Text(str(l['counted_label'], '—'), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
            const SizedBox(height: 16),
            if (canCount) ...[
              OutlinedButton(onPressed: _busy || _changed.isEmpty ? null : () => _act(_save), child: const Text('Save counts')),
              const SizedBox(height: 8),
              FilledButton(onPressed: _busy ? null : () => _act(() async { await _save(); await ref.read(apiClientProvider).post('$_key/submit'); }), child: const Text('Submit for approval')),
            ],
            if (boolOf(st['can_approve'])) ...[
              FilledButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final yes = await confirm(context, title: 'Approve ${str(st['number'])}?', message: 'Each difference is applied to the stock now.', confirmLabel: 'Approve');
                        if (yes) await _act(() async => ref.read(apiClientProvider).post('$_key/approve'));
                      },
                child: const Text('Approve'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final note = await askText(context, title: 'Send back', hint: 'What should be counted again?', okLabel: 'Send back');
                        if (note != null && note.isNotEmpty) await _act(() async => ref.read(apiClientProvider).post('$_key/send-back', data: {'note': note}));
                      },
                child: const Text('Send back'),
              ),
            ],
            if (st['status'] == 'submitted' && !boolOf(st['can_approve']))
              Text('Someone allowed to approve stocktakes (not the person who submitted it) approves it.', style: theme.textTheme.bodySmall),
            if (boolOf(st['can_cancel'])) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final yes = await confirm(context, title: 'Cancel ${str(st['number'])}?', message: 'Nothing changes in the stock.', confirmLabel: 'Cancel it', destructive: true);
                        if (yes) await _act(() async => ref.read(apiClientProvider).post('$_key/cancel'));
                      },
                child: const Text('Cancel'),
              ),
            ],
          ]);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- returns

const _returnTone = {'pending': Tone.warning, 'approved': Tone.success, 'rejected': Tone.danger};
const _returnLabel = {'pending': 'Waiting', 'approved': 'Approved', 'rejected': 'Refused'};

class ReturnsTab extends ConsumerStatefulWidget {
  const ReturnsTab({super.key});
  @override
  ConsumerState<ReturnsTab> createState() => _ReturnsTabState();
}

class _ReturnsTabState extends ConsumerState<ReturnsTab> {
  String _status = 'pending';
  String? _busy;

  String get _key => withQuery('/vendor/store/returns', {'status': _status});

  Future<void> _decide(Json r, bool approve) async {
    String? reason;
    if (approve) {
      final yes = await confirm(context, title: 'Approve ${str(r['number'])}?', message: '${formatRwf(intOf(r['refund_rwf']))} goes back to the customer.', confirmLabel: 'Approve');
      if (!yes) return;
    } else {
      reason = await askText(context, title: 'Refuse ${str(r['number'])}', hint: 'Why is the return refused?', okLabel: 'Refuse');
      if (reason == null || reason.isEmpty) return;
    }
    if (!mounted) return;
    setState(() => _busy = str(r['id']));
    await runAction(context, () => ref.read(apiClientProvider).post('/vendor/store/returns/${r['id']}/${approve ? 'approve' : 'reject'}', data: approve ? {} : {'reason': reason}));
    if (!mounted) return;
    setState(() => _busy = null);
    ref.invalidate(moduleGetProvider(_key));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = ref.watch(moduleGetProvider(_key));
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(moduleGetProvider(_key)),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        DropdownButtonFormField<String>(
          initialValue: _status,
          decoration: InputDecoration(labelText: trn('Show')),
          items: const [
            DropdownMenuItem(value: 'pending', child: Text('Waiting for approval')),
            DropdownMenuItem(value: 'approved', child: Text('Approved')),
            DropdownMenuItem(value: 'rejected', child: Text('Refused')),
            DropdownMenuItem(value: '', child: Text('All')),
          ],
          onChanged: (v) => setState(() => _status = v ?? 'pending'),
        ),
        const SizedBox(height: 6),
        Text('To record a return, open the finished order in Orders and choose “Record a return”.', style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        ...data.when(
          loading: () => [const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))],
          error: (e, _) => [ErrorState(error: e, onRetry: () => ref.invalidate(moduleGetProvider(_key)))],
          data: (json) {
            final rows = asJsonList(json['returns']);
            if (rows.isEmpty) return [const SizedBox(height: 240, child: EmptyState(icon: Icons.undo_rounded, title: 'No returns here'))];
            return [
              for (final r in rows) ...[
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${str(r['number'])} · ${str(r['order_number'])}', style: theme.textTheme.titleMedium)),
                      StatusChip(label: _returnLabel[str(r['status'])] ?? '', tone: _returnTone[str(r['status'])] ?? Tone.neutral, dense: true),
                    ]),
                    const SizedBox(height: 6),
                    for (final l in asJsonList(r['lines']))
                      Text('${str(l['quantity_label'])} ${str(l['name'])} · ${l['condition'] == 'resellable' ? 'back on the shelf' : 'thrown away'} · ${formatRwf(intOf(l['refund_rwf']))}', style: theme.textTheme.bodySmall),
                    Text('“${str(r['reason'])}”', style: theme.textTheme.bodySmall),
                    const SizedBox(height: 4),
                    Text('${formatRwf(intOf(r['refund_rwf']))} ${r['refund_via'] == 'app' ? 'back through KitchenLink' : 'back at the till'}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    if (r['status'] == 'rejected') Text('Refused: ${str(r['rejection_reason'])}', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                    if (boolOf(r['can_decide'])) ...[
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(child: FilledButton(onPressed: _busy != null ? null : () => _decide(r, true), child: const Text('Approve'))),
                        const SizedBox(width: 8),
                        OutlinedButton(onPressed: _busy != null ? null : () => _decide(r, false), child: const Text('Refuse')),
                      ]),
                    ] else if (r['status'] == 'pending')
                      Text('Someone allowed to approve returns (not the person who recorded it) decides.', style: theme.textTheme.bodySmall),
                  ]),
                ),
                const SizedBox(height: 10),
              ],
            ];
          },
        ),
      ]),
    );
  }
}

/// Record products a customer brought back from a finished order.
class ReturnScreen extends ConsumerStatefulWidget {
  const ReturnScreen({super.key, required this.order});
  final Json order;
  @override
  ConsumerState<ReturnScreen> createState() => _ReturnScreenState();
}

class _ReturnScreenState extends ConsumerState<ReturnScreen> {
  final Map<String, TextEditingController> _qty = {};
  final Map<String, String> _condition = {};
  final _reason = TextEditingController();
  bool _busy = false;

  String get _key => '/vendor/store/orders/${widget.order['id']}/returnable';

  @override
  void dispose() {
    for (final c in _qty.values) {
      c.dispose();
    }
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final lines = [
      for (final e in _qty.entries)
        if ((int.tryParse(e.value.text.trim()) ?? 0) > 0) {'item_id': e.key, 'quantity': int.parse(e.value.text.trim()), 'condition': _condition[e.key] ?? 'resellable'},
    ];
    if (lines.isEmpty || _reason.text.trim().isEmpty) {
      showError(context, 'Pick what came back and say why.');
      return;
    }
    setState(() => _busy = true);
    final r = await runAction(context, () async => asJson(await ref.read(apiClientProvider).post('/vendor/store/returns', data: {'order_id': widget.order['id'], 'reason': _reason.text.trim(), 'lines': lines})));
    if (!mounted) return;
    setState(() => _busy = false);
    if (r == null) return;
    showSuccess(context, 'Return ${str(r['number'])} recorded: ${formatRwf(intOf(r['refund_rwf']))}. Someone allowed to approve returns approves it.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = ref.watch(moduleGetProvider(_key));
    return Scaffold(
      appBar: AppBar(title: Text('Return from ${str(widget.order['order_number'])}')),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(moduleGetProvider(_key))),
        data: (json) {
          if (!boolOf(json['eligible'])) return Padding(padding: const EdgeInsets.all(24), child: Text(str(json['why_not'])));
          final lines = asJsonList(json['lines']).where((l) => intOf(l['returnable']) > 0).toList();
          if (lines.isEmpty) return const Padding(padding: EdgeInsets.all(24), child: Text('Everything from this order was already brought back.'));
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            Text(
              json['refund_via'] == 'app'
                  ? 'Paid in the app: the money goes back to the customer through KitchenLink, out of your balance (the commission on it comes back to you).'
                  : 'Paid in person: give the money back at the till.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            for (final l in lines)
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(l['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('Bought ${str(l['quantity_label'])} · ${formatRwf(intOf(l['price_per_step_rwf']))} each · up to ${intOf(l['returnable'])} can come back', style: theme.textTheme.bodySmall),
                  const SizedBox(height: 6),
                  Row(children: [
                    SizedBox(
                      width: 90,
                      child: TextField(
                        controller: _qty.putIfAbsent(str(l['item_id']), TextEditingController.new),
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: trn('How many'), isDense: true),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _condition[str(l['item_id'])] ?? 'resellable',
                        isDense: true,
                        items: const [
                          DropdownMenuItem(value: 'resellable', child: Text('Can be sold again')),
                          DropdownMenuItem(value: 'damaged', child: Text('Damaged, throw away')),
                        ],
                        onChanged: (v) => setState(() => _condition[str(l['item_id'])] = v ?? 'resellable'),
                      ),
                    ),
                  ]),
                ]),
              ),
            const SizedBox(height: 10),
            TextField(controller: _reason, decoration: InputDecoration(labelText: trn('Why it came back'), hintText: trn('e.g. Sour milk, unopened tray'))),
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: _busy ? null : _send, icon: const Icon(Icons.undo_rounded), label: const Text('Record return')),
          ]);
        },
      ),
    );
  }
}
