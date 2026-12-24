import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'ops_kit.dart';

const _kinds = {
  'leftover': ('Leftovers', Icons.soup_kitchen_outlined, Tone.neutral, 'Already paid · no charge'),
  'takeaway': ('Takeaway', Icons.shopping_bag_outlined, Tone.brand, 'On the table bill'),
  'delivery': ('Delivery', Icons.local_shipping_outlined, Tone.info, 'Dispatched once packed'),
  'pickup': ('Pickup', Icons.inventory_2_outlined, Tone.warning, 'The customer collects it'),
};

/// Packing (the website's VendorPackingPage): what to pack, what is packed
/// and waiting, and problems.
class PackingScreen extends ConsumerStatefulWidget {
  const PackingScreen({super.key});

  @override
  ConsumerState<PackingScreen> createState() => _PackingScreenState();
}

class _PackingScreenState extends ConsumerState<PackingScreen> with OpsPage {
  String kind = '';

  @override
  Duration? get every => const Duration(seconds: 8);

  @override
  Future<Object?> fetch() => api.get('/vendor/packing', query: {if (kind.isNotEmpty) 'kind': kind});

  String _t(Json t) => Uri.encodeComponent(str(t['id']));

  Future<void> _issue(Json t) async {
    final result = await showModalBottomSheet<(String, bool)>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _IssueSheet(task: t));
    if (result == null) return;
    await run('i${t['id']}', () => api.post('/vendor/packing/${_t(t)}/issue', data: {'issue': result.$1, if (result.$2) 'cancel': true}), success: result.$2 ? 'Withdrawn.' : 'The team was told.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Packing')),
      body: body(
        header: [
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final e in const {'': 'Everything', 'delivery': 'Delivery', 'takeaway': 'Takeaway', 'leftover': 'Leftovers', 'pickup': 'Pickup'}.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text(e.value), selected: kind == e.key, onSelected: (_) {
                    setState(() => kind = e.key);
                    load();
                  }),
                ),
            ]),
          ),
        ],
        (json) {
          final tasks = asJsonList(json['tasks']);
          final out = <Widget>[];
          for (final (status, title, empty, icon) in const [
            ('requested', 'To pack', 'Nothing to pack', Icons.inventory_2_outlined),
            ('packed', 'Packed, waiting', 'Nothing waiting', Icons.check_box_outlined),
          ]) {
            final list = tasks.where((t) => t['status'] == status).toList();
            out.add(Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
              child: Row(children: [
                Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                StatusChip(label: '${list.length}', dense: true),
              ]),
            ));
            if (list.isEmpty) out.add(SizedBox(height: 120, child: EmptyState(icon: icon, title: empty)));
            for (final t in list) {
              out.add(_card(t));
            }
          }
          return out;
        },
      ),
    );
  }

  Widget _card(Json t) {
    final k = _kinds[str(t['kind'])] ?? ('Order', Icons.inventory_2_outlined, Tone.neutral, '');
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(k.$2, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(str(t['table_label'], str(t['order_number'])), style: const TextStyle(fontWeight: FontWeight.w900)),
                Text('${tr(k.$1)} · ${tr(k.$4)} · ${intOf(t['waiting_minutes'])} min', style: theme.textTheme.bodySmall),
              ]),
            ),
            StatusChip(label: k.$1, tone: k.$3, dense: true),
          ]),
          const SizedBox(height: 8),
          for (final it in asJsonList(t['items'])) Text('${intOf(it['quantity'])}× ${str(it['name'])}'),
          if (str(t['instructions']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('“${str(t['instructions'])}”', style: theme.textTheme.bodySmall)),
          if (str(t['issue']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Note(str(t['issue']), tone: Tone.danger, icon: Icons.warning_amber_rounded)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (t['status'] == 'requested' && ws.canIn('packing.pack'))
              FilledButton(onPressed: busy.isNotEmpty ? null : () => run('p${t['id']}', () => api.post('/vendor/packing/${_t(t)}/pack')), child: const Text('Packed')),
            if (t['status'] == 'packed' && ws.canIn('packing.handover'))
              FilledButton(onPressed: busy.isNotEmpty ? null : () => run('h${t['id']}', () => api.post('/vendor/packing/${_t(t)}/handover')), child: const Text('Handed over')),
            if (ws.canIn('packing.report_issue') || ws.canIn('packing.pack')) OutlinedButton(onPressed: busy.isNotEmpty ? null : () => _issue(t), child: const Text('Problem')),
          ]),
        ]),
      ),
    );
  }
}

class _IssueSheet extends StatefulWidget {
  const _IssueSheet({required this.task});
  final Json task;

  @override
  State<_IssueSheet> createState() => _IssueSheetState();
}

class _IssueSheetState extends State<_IssueSheet> {
  final text = TextEditingController();

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    final canWithdraw = const ['leftover', 'takeaway'].contains(t['kind']);
    final empty = text.text.trim().isEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Problem with ${str(t['table_label'], str(t['order_number']))}', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        TextField(
          controller: text,
          maxLength: 200,
          minLines: 3,
          maxLines: 5,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(hintText: trn('Missing item, no containers, spilled…')),
        ),
        Row(children: [
          Expanded(child: FilledButton(onPressed: empty ? null : () => Navigator.pop(context, (text.text.trim(), false)), child: const Text('Tell the team'))),
          if (canWithdraw) ...[
            const SizedBox(width: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: toneColors(context, Tone.danger).foreground),
              onPressed: () => Navigator.pop(context, (text.text.trim(), true)),
              child: const Text('Withdraw'),
            ),
          ],
        ]),
      ]),
    );
  }
}
