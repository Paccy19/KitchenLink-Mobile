import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'floor_screens.dart' show selectField;
import 'ops_kit.dart';

/// Tables & QR codes (the website's VendorTablesPage): tables, their seats'
/// own QR codes, merging, closing a visit and paying seats at the counter.
class TablesScreen extends ConsumerStatefulWidget {
  const TablesScreen({super.key});

  @override
  ConsumerState<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends ConsumerState<TablesScreen> with OpsPage {
  @override
  Duration? get every => const Duration(seconds: 15);

  @override
  Future<Object?> fetch() => api.get('/vendor/tables');

  String _id(Json t) => Uri.encodeComponent(str(t['id']));

  Future<void> _edit(Object table) async {
    final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _TableForm(table: table));
    if (ok == true) await load(silent: true);
  }

  Future<void> _merge(Json table, List<Json> tables) async {
    final others = tables.where((t) => t['id'] != table['id'] && boolOf(t['occupied'])).toList();
    if (others.isEmpty) {
      showSuccess(context, 'No other table has orders or a bill.');
      return;
    }
    final from = await pickOne<String>(context, 'Merge which table into ${str(table['label'])}?', {for (final t in others) str(t['id']): str(t['label'])});
    if (from == null) return;
    await run('m:${table['id']}', () => api.post('/vendor/tables/${_id(table)}/merge', data: {'from_table_id': from}), success: 'Tables merged.');
  }

  Future<void> _closeVisit(Json table) async {
    final yes = await confirm(context,
        title: 'Close the dining session at ${str(table['label'])}?',
        message: 'Active seat sessions will end. Unserved or unpaid orders must be resolved first.',
        confirmLabel: 'Close visit');
    if (yes) await run('close:${table['id']}', () => api.post('/vendor/tables/${_id(table)}/session/close'), success: 'Visit closed.');
  }

  Future<void> _delete(Json table) async {
    final yes = await confirm(context, title: 'Remove ${str(table['label'])}?', message: 'Its QR code will stop working.', confirmLabel: 'Remove', destructive: true);
    if (yes) await run('d:${table['id']}', () => api.delete('/vendor/tables/${_id(table)}'), success: 'Table removed.');
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = ws.canIn('tables.create');
    return Scaffold(
      appBar: AppBar(title: const Text('Tables & QR codes'), actions: [
        if (canCreate) TextButton(onPressed: () => _edit('batch'), child: const Text('Add several')),
      ]),
      floatingActionButton: canCreate ? FloatingActionButton.extended(onPressed: () => _edit('new'), icon: const Icon(Icons.add), label: const Text('Add table')) : null,
      body: body((json) {
        final tables = asJsonList(json['tables']);
        if (tables.isEmpty) {
          return [const SizedBox(height: 260, child: EmptyState(icon: Icons.qr_code_2, title: 'No tables yet', message: 'Add your tables to print a QR code for each one.'))];
        }
        return [for (final t in tables) _card(t, tables), const SizedBox(height: 70)];
      }),
    );
  }

  Widget _card(Json table, List<Json> tables) {
    final theme = Theme.of(context);
    final active = boolOf(table['is_active'], true);
    final invoice = table['open_invoice'] is Map ? asJson(table['open_invoice']) : null;
    final details = [str(table['area']), if (table['capacity'] != null) '${intOf(table['capacity'])} seats'].where((s) => s.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Opacity(
        opacity: active ? 1 : 0.75,
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(table['label']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                  Text(details.isEmpty ? 'No area' : details, style: theme.textTheme.bodySmall),
                ]),
              ),
              !active
                  ? const StatusChip(label: 'Off', tone: Tone.danger, dense: true)
                  : boolOf(table['occupied'])
                      ? const StatusChip(label: 'In use', tone: Tone.warning, dense: true)
                      : const StatusChip(label: 'Free', tone: Tone.success, dense: true),
            ]),
            const SizedBox(height: 6),
            if (intOf(table['active_customer_sessions']) > 0)
              Text('${intOf(table['active_customer_sessions'])} active seat session${intOf(table['active_customer_sessions']) == 1 ? '' : 's'}', style: theme.textTheme.bodySmall),
            if (intOf(table['active_orders']) > 0)
              Text('${intOf(table['active_orders'])} open order${intOf(table['active_orders']) == 1 ? '' : 's'}${intOf(table['ready_items']) > 0 ? ' · ${intOf(table['ready_items'])} ready' : ''}', style: theme.textTheme.bodySmall),
            if (invoice != null) Text('${str(invoice['invoice_number'])}: ${formatRwf(intOf(invoice['balance_due_rwf']))} due', style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (ws.canIn('tables.qr_generate') || ws.canIn('tables.qr_download') || ws.canIn('tables.qr_print'))
                FilledButton.tonalIcon(
                  onPressed: () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _QrScreen(table: table, canRotate: ws.canIn('tables.qr_regenerate'))));
                    await load(silent: true);
                  },
                  icon: const Icon(Icons.qr_code_2, size: 18),
                  label: const Text('QR code'),
                ),
              if (ws.canIn('tables.merge') && boolOf(table['occupied'])) OutlinedButton(onPressed: busy.isNotEmpty ? null : () => _merge(table, tables), child: const Text('Merge')),
              if (ws.canIn('tables.edit') || ws.canIn('tables.activate') || ws.canIn('service.assign_servers'))
                IconButton.outlined(tooltip: trn('Edit ${str(table['label'])}'), onPressed: () => _edit(table), icon: const Icon(Icons.edit_outlined, size: 18)),
              if (table['active_table_session_id'] != null && (ws.canIn('tables.edit') || ws.canIn('tables.assign')))
                OutlinedButton.icon(onPressed: busy.isNotEmpty ? null : () => _closeVisit(table), icon: const Icon(Icons.door_back_door_outlined, size: 18), label: const Text('Close visit')),
              if (table['active_table_session_id'] != null && ws.canIn('tables.view'))
                FilledButton.tonalIcon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => SeatBalancesScreen(table: table, canRecordPayment: ws.canIn('invoices.process_payment'), canReleaseSeat: ws.canIn('tables.assign')),
                  )),
                  icon: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: const Text('Seat balances'),
                ),
              if (ws.canIn('tables.delete'))
                IconButton.outlined(
                  tooltip: trn('Remove ${str(table['label'])}'),
                  color: toneColors(context, Tone.danger).foreground,
                  onPressed: busy.isNotEmpty ? null : () => _delete(table),
                  icon: const Icon(Icons.delete_outline, size: 18),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _TableForm extends ConsumerStatefulWidget {
  const _TableForm({required this.table});

  /// 'new', 'batch' or the table.
  final Object table;

  @override
  ConsumerState<_TableForm> createState() => _TableFormState();
}

class _TableFormState extends ConsumerState<_TableForm> {
  bool get batch => widget.table == 'batch';
  bool get isNew => widget.table == 'new' || batch;
  Json get t => widget.table is Map ? asJson(widget.table) : const {};
  late final label = TextEditingController(text: str(t['label']));
  late final area = TextEditingController(text: str(t['area']));
  late final capacity = TextEditingController(text: t['capacity'] == null ? '' : '${t['capacity']}');
  final prefix = TextEditingController(text: 'Table ');
  final from = TextEditingController(text: '1');
  final to = TextEditingController(text: '10');
  late bool active = boolOf(t['is_active'], true);
  bool busy = false;

  @override
  void dispose() {
    for (final c in [label, area, capacity, prefix, from, to]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => busy = true);
    final api = ref.read(apiClientProvider);
    final cap = int.tryParse(capacity.text.trim());
    final result = await runAction(context, () async {
      if (batch) {
        return api.post('/vendor/tables/batch', data: {
          'prefix': prefix.text,
          'from': int.tryParse(from.text) ?? 1,
          'to': int.tryParse(to.text) ?? 1,
          'area': area.text.trim(),
          'capacity': ?cap,
        });
      }
      final body = {'label': label.text.trim(), 'area': area.text.trim(), 'capacity': cap, if (!isNew) 'is_active': active};
      return isNew ? api.post('/vendor/tables', data: body) : api.patch('/vendor/tables/${Uri.encodeComponent(str(t['id']))}', data: body);
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (result == null) return;
    final skipped = stringList(asJson(result)['skipped']);
    if (skipped.isNotEmpty) showSuccess(context, 'Already existed, skipped: ${skipped.join(', ')}');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(batch ? 'Add several tables' : isNew ? 'Add a table' : 'Edit ${str(t['label'])}', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          if (batch)
            Row(children: [
              Expanded(flex: 2, child: TextField(controller: prefix, decoration: InputDecoration(labelText: trn('Name starts with')))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: from, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('From')))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: to, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('To')))),
            ])
          else
            TextField(controller: label, maxLength: 30, autofocus: true, decoration: InputDecoration(labelText: trn('Table name or number'))),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: area, decoration: InputDecoration(labelText: trn('Area (optional)'), hintText: trn('Terrace, Inside…')))),
            const SizedBox(width: 8),
            SizedBox(width: 130, child: TextField(controller: capacity, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Seats (optional)')))),
          ]),
          if (!isNew)
            SwitchListTile(contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => setState(() => active = v), title: const Text('Taking orders (switch off to stop its QR code)')),
          const SizedBox(height: 12),
          FilledButton(onPressed: busy ? null : _save, child: Text(isNew ? 'Create (QR code made automatically)' : 'Save')),
        ]),
      );
}

/// A table's or a seat's QR code: see it, save it as SVG or PNG, replace it.
class _QrScreen extends ConsumerStatefulWidget {
  const _QrScreen({required this.table, required this.canRotate});
  final Json table;
  final bool canRotate;

  @override
  ConsumerState<_QrScreen> createState() => _QrScreenState();
}

class _QrScreenState extends ConsumerState<_QrScreen> {
  late Json table = widget.table;
  late String seat = asJsonList(table['seats']).isNotEmpty ? '${asJsonList(table['seats']).first['seat_number']}' : '';
  Uint8List? png;
  Object? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> _query(String format) => {'format': format, if (seat.isNotEmpty) 'seat': seat};
  String get _path => '/vendor/tables/${Uri.encodeComponent(str(table['id']))}/qr';
  Json? get _seat => asJsonList(table['seats']).where((s) => '${s['seat_number']}' == seat).firstOrNull;
  String get _label => _seat != null ? '${str(table['label'])} · Seat $seat' : str(table['label']);

  Future<void> _load() async {
    setState(() {
      png = null;
      error = null;
    });
    try {
      final bytes = await ref.read(apiClientProvider).download(_path, query: _query('png'));
      if (mounted) setState(() => png = Uint8List.fromList(bytes));
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  Future<void> _rotate() async {
    final yes = await confirm(context,
        title: 'Make a new QR code?', message: 'The printed code will stop working. Existing customer sessions will remain valid.', confirmLabel: 'Replace', destructive: true);
    if (!yes || !mounted) return;
    setState(() => busy = true);
    final api = ref.read(apiClientProvider);
    final result = await runAction(
      context,
      () => _seat != null ? api.post('/vendor/tables/${Uri.encodeComponent(str(table['id']))}/seats/${Uri.encodeComponent(seat)}/qr/rotate') : api.post('/vendor/tables/${Uri.encodeComponent(str(table['id']))}/qr/rotate'),
      success: 'New QR code made.',
    );
    if (!mounted) return;
    setState(() => busy = false);
    final next = asJson(asJson(result)['table']);
    if (next.isNotEmpty) table = next;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.read(apiClientProvider);
    final file = _label.replaceAll(RegExp('[^A-Za-z0-9]+'), '-');
    return Scaffold(
      appBar: AppBar(title: Text('$_label QR code')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        selectField<String>('QR code for', seat, {'': 'Entire table (legacy)', for (final s in asJsonList(table['seats'])) '${s['seat_number']}': 'Seat ${s['seat_number']}'}, (v) {
          setState(() => seat = v ?? '');
          _load();
        }),
        const SizedBox(height: 16),
        Center(
          child: Container(
            width: 260,
            height: 260,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
            alignment: Alignment.center,
            child: png != null
                ? Image.memory(png!, width: 240, height: 240, semanticLabel: 'QR code for $_label')
                : error != null
                    ? Padding(padding: const EdgeInsets.all(12), child: Text(errorMessage(error!), textAlign: TextAlign.center))
                    : const CircularProgressIndicator(),
          ),
        ),
        const SizedBox(height: 10),
        Text(str(_seat?['menu_url'], str(table['menu_url'])), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () => saveDownload(context, api, _path, '$file-qr.svg', query: _query('svg'), mimeType: 'image/svg+xml'), icon: const Icon(Icons.download, size: 18), label: const Text('SVG'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(onPressed: () => saveDownload(context, api, _path, '$file-qr.png', query: _query('png'), mimeType: 'image/png'), icon: const Icon(Icons.download, size: 18), label: const Text('PNG'))),
        ]),
        const SizedBox(height: 6),
        Text('Save the PNG to print it from your phone or computer.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
        if (widget.canRotate) ...[
          const SizedBox(height: 14),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: toneColors(context, Tone.danger).foreground),
            onPressed: busy ? null : _rotate,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text('Replace ${_seat != null ? 'seat' : 'table'} QR code'),
          ),
        ],
      ]),
    );
  }
}

/// What each seat at the table has paid and owes; the cashier records a
/// payment for several seats at once, and releases paid seats.
class SeatBalancesScreen extends ConsumerStatefulWidget {
  const SeatBalancesScreen({super.key, required this.table, required this.canRecordPayment, required this.canReleaseSeat});
  final Json table;
  final bool canRecordPayment;
  final bool canReleaseSeat;

  @override
  ConsumerState<SeatBalancesScreen> createState() => SeatBalancesScreenState();
}

class SeatBalancesScreenState extends ConsumerState<SeatBalancesScreen> with OpsPage {
  final selected = <String, TextEditingController>{};
  String method = 'cash';
  final reference = TextEditingController();

  /// Kept while the same payment is retried, so it is recorded once.
  (String, String)? _attempt;

  @override
  Future<Object?> fetch() => api.get('/vendor/tables/${Uri.encodeComponent(str(widget.table['id']))}/seat-balances');

  @override
  void dispose() {
    for (final c in selected.values) {
      c.dispose();
    }
    reference.dispose();
    super.dispose();
  }

  List<Json> get _seats => asJsonList(data?['seats']);
  int get _total => selected.values.fold(0, (s, c) => s + (int.tryParse(c.text) ?? 0));

  Future<void> _record() async {
    final allocations = [
      for (final seat in _seats)
        if (selected.containsKey(str(seat['customer_session_id'])))
          {'customer_session_id': seat['customer_session_id'], 'amount_rwf': int.tryParse(selected[str(seat['customer_session_id'])]!.text) ?? 0, 'balance_version': seat['balance_version']},
    ];
    final body = {'seats': allocations, 'method': method, if (reference.text.trim().isNotEmpty) 'reference': reference.text.trim()};
    final fingerprint = body.toString();
    if (_attempt?.$1 != fingerprint) _attempt = (fingerprint, 'cash-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32).toRadixString(36)}');
    final result = await run('record', () => api.post('/vendor/tables/${Uri.encodeComponent(str(widget.table['id']))}/seat-payments', data: {...body, 'idempotency_key': _attempt!.$2}));
    if (result != null && asJson(result)['status'] == 'successful' && mounted) {
      setState(() {
        _attempt = null;
        for (final c in selected.values) {
          c.dispose();
        }
        selected.clear();
        reference.clear();
      });
      showSuccess(context, 'Payment recorded.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${str(widget.table['label'])} · seat balances')),
      body: body((json) {
        final seats = _seats;
        final over = seats.any((s) => selected.containsKey(str(s['customer_session_id'])) && (int.tryParse(selected[str(s['customer_session_id'])]!.text) ?? 0) > intOf(s['balance_rwf']));
        return [
          if (seats.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No active seats.')),
          for (final seat in seats)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    if (widget.canRecordPayment && boolOf(seat['payable']))
                      Checkbox(
                        value: selected.containsKey(str(seat['customer_session_id'])),
                        onChanged: (_) => setState(() {
                          final key = str(seat['customer_session_id']);
                          if (selected.containsKey(key)) {
                            selected.remove(key)?.dispose();
                          } else {
                            selected[key] = TextEditingController(text: '${intOf(seat['balance_rwf'])}');
                          }
                        }),
                      ),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Seat ${seat['seat_number']} · ${str(seat['payment_status']).replaceAll('_', ' ')}', style: const TextStyle(fontWeight: FontWeight.w900)),
                        Text('Paid ${formatRwf(intOf(seat['paid_rwf']))} · Due ${formatRwf(intOf(seat['balance_rwf']))}', style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                    if (widget.canReleaseSeat && seat['payment_status'] == 'paid')
                      TextButton(
                        onPressed: busy.isNotEmpty
                            ? null
                            : () async {
                                final yes = await confirm(context, title: 'Release paid seat ${seat['seat_number']}?', message: 'Its order history will remain in the table session.', confirmLabel: 'Release');
                                if (yes) {
                                  await run('release:${seat['seat_number']}',
                                      () => api.post('/vendor/tables/${Uri.encodeComponent(str(widget.table['id']))}/seats/${Uri.encodeComponent('${seat['seat_number']}')}/release', data: const <String, dynamic>{}));
                                }
                              },
                        child: const Text('Release'),
                      ),
                  ]),
                  if (selected.containsKey(str(seat['customer_session_id'])))
                    TextField(
                      controller: selected[str(seat['customer_session_id'])],
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(labelText: trn('Amount (RWF)')),
                    ),
                  for (final p in asJsonList(seat['payment_history']))
                    Text('${formatRwf(intOf(p['amount_rwf']))} · ${str(p['reference'])} · paid by ${p['payer_seat_number'] != null ? 'Seat ${p['payer_seat_number']}' : 'cashier'}', style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
            ),
          if (widget.canRecordPayment && selected.isNotEmpty) ...[
            const SizedBox(height: 8),
            selectField<String>('Payment method', method, const {'cash': 'Cash', 'mobile_money': 'Mobile money', 'card': 'Card', 'other': 'Other'}, (v) => setState(() => method = v ?? 'cash')),
            const SizedBox(height: 8),
            TextField(controller: reference, maxLength: 80, decoration: InputDecoration(labelText: trn('Receipt reference (optional)'))),
            Text('Selected total: ${formatRwf(_total)}', style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            FilledButton(onPressed: _total <= 0 || over || busy.isNotEmpty ? null : _record, child: const Text('Record payment for selected seats')),
          ],
        ];
      }),
    );
  }
}
