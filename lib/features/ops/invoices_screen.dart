import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'floor_screens.dart' show selectField;
import 'ops_kit.dart';
import 'tables_screen.dart' show SeatBalancesScreen;

const _statusTone = {'unpaid': Tone.warning, 'partially_paid': Tone.info, 'paid': Tone.success, 'refunded': Tone.neutral, 'void': Tone.danger};
const _statusLabel = {'unpaid': 'Unpaid', 'partially_paid': 'Part paid', 'paid': 'Paid', 'refunded': 'Refunded', 'void': 'Void'};
const _methods = {'cash': 'Cash', 'mobile_money': 'Mobile Money', 'card': 'Card', 'other': 'Other'};

StatusChip _statusChip(Object? status) => StatusChip(label: _statusLabel[str(status)] ?? str(status), tone: _statusTone[str(status)] ?? Tone.neutral, dense: true);

String _newKey() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Invoices & payments (the website's VendorInvoicesPage). A table's bill
/// gathers everything ordered at the table into one invoice; app orders get
/// their own, already paid online. Cashiers take full or part payments.
class InvoicesScreen extends ConsumerStatefulWidget {
  const InvoicesScreen({super.key, this.invoiceId});

  /// Opens this invoice at once (`/invoices?invoice=…`, as on the website).
  final String? invoiceId;

  @override
  ConsumerState<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends ConsumerState<InvoicesScreen> with OpsPage {
  String tab = 'open';
  final search = TextEditingController();

  @override
  Duration? get every => const Duration(seconds: 12);

  @override
  Future<Object?> fetch() => api.get('/vendor/invoices', query: {
        if (tab.isNotEmpty) 'status': tab,
        if (search.text.trim().isNotEmpty) 'q': search.text.trim(),
        'limit': 50,
      });

  @override
  void initState() {
    super.initState();
    final id = widget.invoiceId;
    if (id != null && id.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _open(id);
      });
    }
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _open(String id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => InvoiceScreen(invoiceId: id)));
    if (mounted) load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final summary = asJson(data?['summary']);
    final due = intOf(summary['open_balance_rwf']);
    return Scaffold(
      appBar: AppBar(title: const Text('Invoices & payments')),
      body: body(header: [
        Row(children: [
          Expanded(child: _Stat(label: 'Open bills', value: '${intOf(summary['open_count'])}')),
          const SizedBox(width: 10),
          Expanded(child: _Stat(label: 'Still to collect', value: formatRwf(due), tone: due > 0 ? Tone.warning : null)),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: Segments<String>(value: tab, options: const {'open': 'Open bills', 'paid': 'Paid', '': 'All'}, onChanged: (v) => setState(() {
                tab = v;
                data = null;
                load();
              })),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: search,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => load(),
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: trn('Invoice, order or table')),
        ),
        const SizedBox(height: 10),
      ], (json) {
        final invoices = asJsonList(json['invoices']);
        if (invoices.isEmpty) {
          return [const EmptyState(icon: Icons.receipt_long_outlined, title: 'No invoices here', message: 'Bills appear as soon as a table orders or an app order is paid.')];
        }
        final small = Theme.of(context).textTheme.bodySmall;
        return [
          for (final inv in invoices)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                onTap: () => _open(str(inv['id'])),
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        '${str(inv['invoice_number'])} · ${inv['table'] is Map ? str(asJson(inv['table'])['label']) : inv['kind'] == 'programme' ? tr('Programme fee') : tr('App order')}',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                      Text(
                        '${whenLabel(inv['created_at'])} · ${intOf(inv['line_count'])} ${intOf(inv['line_count']) == 1 ? 'item' : 'items'}${boolOf(inv['is_open']) && inv['kind'] == 'table' ? ' · ${tr('table still ordering')}' : ''}',
                        style: small,
                      ),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(formatRwf(intOf(inv['total_rwf'])), style: const TextStyle(fontWeight: FontWeight.w900)),
                    if (intOf(inv['balance_due_rwf']) > 0 && inv['status'] != 'paid')
                      Text('${formatRwf(intOf(inv['balance_due_rwf']))} due', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: toneColors(context, Tone.warning).foreground)),
                    const SizedBox(height: 4),
                    _statusChip(inv['status']),
                  ]),
                ]),
              ),
            ),
        ];
      }),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.tone});
  final String label;
  final String value;
  final Tone? tone;

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.all(12),
        color: tone == null ? null : toneColors(context, tone!).background,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(value, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
        ]),
      );
}

/// A payment that was sent but whose answer never came: retried with the
/// same key so it is recorded once (the website keeps it in sessionStorage).
final _pendingPayments = <String, Json>{};

/// One invoice: the bill, payments and refunds, taking a payment, and the
/// cashier's tools (discount, code, customer, points, split, cancel, refund).
class InvoiceScreen extends ConsumerStatefulWidget {
  const InvoiceScreen({super.key, required this.invoiceId});
  final String invoiceId;

  @override
  ConsumerState<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends ConsumerState<InvoiceScreen> with OpsPage {
  final amount = TextEditingController();
  final reference = TextEditingController();
  String? method;
  int? _seededBalance;

  String get _id => Uri.encodeComponent(widget.invoiceId);
  Json? get _attempt => _pendingPayments[widget.invoiceId];

  @override
  Duration? get every => const Duration(seconds: 15);

  @override
  Future<Object?> fetch() => api.get('/vendor/invoices/$_id');

  @override
  void initState() {
    super.initState();
    final attempt = _attempt;
    if (attempt != null) {
      amount.text = '${intOf(attempt['amount_rwf'])}';
      method = str(attempt['method']);
      reference.text = str(attempt['reference']);
    }
  }

  @override
  void dispose() {
    amount.dispose();
    reference.dispose();
    super.dispose();
  }

  bool _mayTake(String m) => ws.canIn('invoices.process_payment') || ws.canIn(m == 'cash' ? 'invoices.cash' : 'invoices.digital');
  bool get _partialOk => ws.canIn('invoices.process_payment') || ws.canIn('invoices.partial');

  /// Shows the server's answer (a write returns the invoice, sometimes as `original`).
  void _show(Object? result) {
    final json = asJson(result);
    final invoice = json['original'] is Map ? asJson(json['original']) : json;
    if (invoice['id'] != null && mounted) setState(() => data = invoice);
  }

  Future<void> _pay(Json invoice) async {
    final attempt = _attempt ??
        {
          'amount_rwf': int.tryParse(amount.text) ?? 0,
          'method': method ?? 'cash',
          'reference': reference.text.trim(),
          'idempotency_key': _newKey(),
        };
    _pendingPayments[widget.invoiceId] = attempt;
    setState(() => busy = 'pay');
    try {
      _show(await api.post('/vendor/invoices/$_id/payments', data: attempt));
      _pendingPayments.remove(widget.invoiceId);
      reference.clear();
      _seededBalance = null;
      if (mounted) showSuccess(context, 'Payment recorded.');
    } catch (e) {
      // A refusal from the server is final; only a lost answer keeps the attempt to retry.
      if (e is ApiException && !e.isNetwork && (e.statusCode ?? 500) < 500) {
        _pendingPayments.remove(widget.invoiceId);
        if (e.statusCode == 409) await load(silent: true);
      }
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => busy = '');
    }
  }

  Future<void> _refund(Json invoice) async {
    final result = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RefundSheet(max: intOf(invoice['refundable_rwf'])),
    );
    if (result == null) return;
    final answer = await run('refund', () => api.post('/vendor/invoices/$_id/refunds', data: result), success: 'Refund recorded.', reload: false);
    if (answer != null) _show(answer);
  }

  Future<void> _write(String key, Future<Object?> Function() action, {String? success}) async {
    final answer = await run(key, action, success: success, reload: false);
    if (answer != null) {
      _show(answer);
    } else {
      await load(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final invoice = data;
    return Scaffold(
      appBar: AppBar(title: Text(invoice == null ? 'Invoice' : 'Invoice ${str(invoice['invoice_number'])}')),
      body: body((inv) {
        final lines = asJsonList(inv['lines']);
        final seatAccounts = lines.any((l) => strOrNull(l['customer_session_id']) != null);
        final accepts = boolOf(inv['accepts_payments']);
        final balance = intOf(inv['balance_due_rwf']);
        final methods = {for (final e in _methods.entries) if (_mayTake(e.key)) e.key: e.value};
        if (_attempt == null && _seededBalance != balance) {
          _seededBalance = balance;
          amount.text = balance > 0 ? '$balance' : '';
        }
        method ??= ws.canIn('invoices.process_payment') || ws.canIn('invoices.cash') ? 'cash' : 'mobile_money';
        if (!methods.containsKey(method) && methods.isNotEmpty) method = methods.keys.first;
        final value = int.tryParse(amount.text) ?? 0;
        final table = inv['table'] is Map ? asJson(inv['table']) : null;
        final mayDocs = allowed('GET /vendor/invoices/:invoice_id/document');
        final attempt = _attempt;
        return [
          Wrap(spacing: 6, runSpacing: 6, children: [
            _statusChip(inv['status']),
            if (table != null) StatusChip(label: str(table['label']), tone: Tone.brand, dense: true),
            if (inv['kind'] == 'order') const StatusChip(label: 'Paid online in the app', tone: Tone.neutral, dense: true),
            if (inv['kind'] == 'programme') const StatusChip(label: 'Programme fee', tone: Tone.brand, dense: true),
            if (boolOf(inv['is_open']) && inv['kind'] == 'table') const StatusChip(label: 'Table still ordering', tone: Tone.warning, dense: true),
          ]),
          const SizedBox(height: 12),
          _Bill(invoice: inv),
          if (inv['kind'] == 'table' && table != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_seat_outlined),
              label: const Text('Seat balances and allocations'),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => SeatBalancesScreen(table: table, canRecordPayment: ws.canIn('invoices.process_payment'), canReleaseSeat: ws.canIn('tables.assign')),
                ));
                if (mounted) load(silent: true);
              },
            ),
          ],
          if (asJsonList(inv['payments']).isNotEmpty || asJsonList(inv['refunds']).isNotEmpty) ...[
            const SizedBox(height: 12),
            const SectionHeader('Payments'),
            for (final p in asJsonList(inv['payments']))
              _PayRow(
                text: [str(p['method_label']), strOrNull(p['reference']), strOrNull(p['received_by']), whenLabel(p['at'])].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
                amount: formatRwf(intOf(p['amount_rwf'])),
              ),
            for (final r in asJsonList(inv['refunds']))
              _PayRow(
                text: '${tr('Refund')} (${str(r['method_label'])}) · ${str(r['reason'])} · ${whenLabel(r['at'])}',
                amount: '−${formatRwf(intOf(r['amount_rwf']))}',
                tone: Tone.danger,
              ),
          ],
          const SizedBox(height: 12),
          if (accepts && inv['kind'] == 'table' && seatAccounts)
            const Note('This table has independent seat accounts. Use the seat balances above to allocate payments; the shared invoice total cannot settle seats implicitly.', tone: Tone.info),
          if (accepts && !seatAccounts)
            methods.isEmpty
                ? const Note('Payments are taken by the cashier.', tone: Tone.neutral, icon: Icons.lock_outline)
                : AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('Take a payment · ${formatRwf(balance)} due', style: const TextStyle(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 10),
                      TextField(
                        controller: amount,
                        enabled: attempt == null,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(labelText: trn('Amount (RWF)')),
                      ),
                      const SizedBox(height: 8),
                      IgnorePointer(
                        ignoring: attempt != null,
                        child: selectField<String>('How they paid', method, methods, (v) => setState(() => method = v)),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: reference,
                        enabled: attempt == null,
                        maxLength: 80,
                        decoration: InputDecoration(labelText: trn('Reference (optional)'), hintText: trn('Mobile money ID…')),
                      ),
                      if (!_partialOk && value < balance)
                        const Padding(padding: EdgeInsets.only(bottom: 6), child: Note('Part payments need a cashier who may take them.')),
                      if (attempt != null)
                        const Padding(padding: EdgeInsets.only(bottom: 6), child: Note('Payment outcome is not confirmed. Retry this same attempt to avoid recording it twice.')),
                      FilledButton(
                        onPressed: busy.isNotEmpty || (attempt == null && (value <= 0 || (!_partialOk && value < balance))) ? null : () => _pay(inv),
                        child: Text(attempt != null
                            ? 'Retry ${formatRwf(intOf(attempt['amount_rwf']))} payment'
                            : 'Record ${formatRwf(value)}${value < balance ? ' (${tr('part payment')})' : ''}'),
                      ),
                    ]),
                  ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (mayDocs) ...[
              OutlinedButton.icon(
                icon: const Icon(Icons.download_outlined),
                label: const Text('Download invoice'),
                onPressed: () => saveDownload(context, api, '/vendor/invoices/$_id/document', 'invoice-${str(inv['invoice_number'])}.html', query: {'kind': 'invoice', 'download': 'true'}, mimeType: 'text/html'),
              ),
              if (intOf(inv['amount_paid_rwf']) > 0)
                OutlinedButton.icon(
                  icon: const Icon(Icons.receipt_outlined),
                  label: const Text('Receipt'),
                  onPressed: () => saveDownload(context, api, '/vendor/invoices/$_id/document', 'receipt-${str(inv['invoice_number'])}.html', query: {'kind': 'receipt', 'download': 'true'}, mimeType: 'text/html'),
                ),
            ],
            if (boolOf(inv['is_open']) && inv['kind'] == 'table' && (ws.canIn('invoices.edit') || ws.canIn('tables.close_sessions') || ws.canIn('reservations.manage_sessions')))
              OutlinedButton(
                onPressed: busy.isNotEmpty ? null : () => _write('close', () => api.post('/vendor/invoices/$_id/close', data: const <String, dynamic>{}), success: 'Table session ended.'),
                child: const Text('End table session'),
              ),
            if ((ws.canIn('invoices.edit') || ws.canIn('invoices.discounts') || ws.canIn('promotions.manual_discounts')) && accepts)
              OutlinedButton(
                onPressed: busy.isNotEmpty
                    ? null
                    : () async {
                        final v = await askText(context, title: 'Discount in RWF (0 to remove)', initial: '${intOf(inv['discount_rwf'])}', keyboard: TextInputType.number, required: true, confirmLabel: 'Save');
                        if (v != null) await _write('disc', () => api.patch('/vendor/invoices/$_id', data: {'discount_rwf': int.tryParse(v) ?? 0}), success: 'Discount saved.');
                      },
                child: const Text('Discount'),
              ),
            if (accepts && inv['kind'] == 'table') ..._extras(inv, lines),
            if (allowed('POST /vendor/invoices/:invoice_id/refunds') && intOf(inv['refundable_rwf']) > 0)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: toneColors(context, Tone.danger).foreground),
                icon: const Icon(Icons.undo),
                label: const Text('Refund'),
                onPressed: busy.isNotEmpty ? null : () => _refund(inv),
              ),
          ]),
        ];
      }),
    );
  }

  /// The website's BillExtras on an unpaid table bill.
  List<Widget> _extras(Json inv, List<Json> lines) {
    final canCustomer = ws.canIn('customers.view') && const ['invoices.edit', 'customers.loyalty', 'customers.discounts', 'invoices.process_payment'].any(ws.canIn);
    final live = lines.where((l) => !boolOf(l['voided'])).toList();
    return [
      if (const ['invoices.discounts', 'promotions.manual_discounts', 'invoices.process_payment', 'invoices.edit'].any(ws.canIn))
        OutlinedButton(
          onPressed: busy.isNotEmpty
              ? null
              : () async {
                  final code = await askText(context, title: 'Discount code', hint: 'CODE', required: true, confirmLabel: 'Apply', maxLength: 40);
                  if (code != null) await _write('code', () => api.post('/vendor/invoices/$_id/apply-code', data: {'code': code.toUpperCase()}), success: 'Code applied.');
                },
          child: const Text('Discount code'),
        ),
      if (canCustomer)
        OutlinedButton(
          onPressed: busy.isNotEmpty ? null : () => _pickCustomer(inv),
          child: Text(strOrNull(inv['kitchen_customer_id']) != null ? 'Change customer' : 'Add customer'),
        ),
      if (ws.canIn('customers.loyalty') && strOrNull(inv['kitchen_customer_id']) != null)
        OutlinedButton(
          onPressed: busy.isNotEmpty
              ? null
              : () async {
                  final v = await askText(context, title: 'Spend points', hint: 'Points to spend', keyboard: TextInputType.number, required: true, confirmLabel: 'Spend');
                  if (v != null) await _write('points', () => api.post('/vendor/invoices/$_id/redeem-points', data: {'points': int.tryParse(v) ?? 0}), success: 'Points spent.');
                },
          child: const Text('Spend points'),
        ),
      if ((ws.canIn('invoices.split') || ws.canIn('tables.split_bills')) && live.length > 1)
        OutlinedButton(onPressed: busy.isNotEmpty ? null : () => _split(live), child: const Text('Split bill')),
      if (intOf(inv['amount_paid_rwf']) == 0 && ws.canIn('invoices.cancel'))
        OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: toneColors(context, Tone.danger).foreground),
          onPressed: busy.isNotEmpty
              ? null
              : () async {
                  final reason = await askText(context, title: 'Why cancel this bill?', required: true, confirmLabel: 'Cancel bill');
                  if (reason != null) await _write('cancel', () => api.post('/vendor/invoices/$_id/cancel', data: {'reason': reason}), success: 'Bill cancelled.');
                },
          child: const Text('Cancel bill'),
        ),
    ];
  }

  Future<void> _pickCustomer(Json inv) async {
    List<Json> customers;
    try {
      customers = asJsonList(asJson(await api.get('/vendor/customers', query: {'limit': 100}))['customers']);
    } catch (e) {
      if (mounted) showError(context, e);
      return;
    }
    if (!mounted) return;
    final picked = await pickOne<String>(context, 'Customer on this bill', {
      '': 'No customer',
      for (final c in customers)
        str(c['id']):
            '${str(c['name'])}${strOrNull(c['phone']) != null ? ' · ${c['phone']}' : ''} · ${intOf(c['loyalty_points'])} pts${intOf(c['discount_percent']) > 0 ? ' · ${intOf(c['discount_percent'])}%' : ''}',
    });
    if (picked == null) return;
    await _write('customer', () => api.put('/vendor/invoices/$_id/customer', data: {'customer_id': picked.isEmpty ? null : picked}), success: 'Customer saved.');
  }

  Future<void> _split(List<Json> lines) async {
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SplitSheet(lines: lines),
    );
    if (picked == null || picked.isEmpty) return;
    await _write('split', () => api.post('/vendor/invoices/$_id/split', data: {'line_ids': picked}), success: 'A separate bill was made.');
  }
}

class _PayRow extends StatelessWidget {
  const _PayRow({required this.text, required this.amount, this.tone});
  final String text;
  final String amount;
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final color = tone == null ? null : toneColors(context, tone!).foreground;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: color))),
        Text(amount, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
      ]),
    );
  }
}

/// The bill: lines grouped by department, then the totals.
class _Bill extends StatelessWidget {
  const _Bill({required this.invoice});
  final Json invoice;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Json>>{};
    for (final line in asJsonList(invoice['lines']).where((l) => !boolOf(l['voided']))) {
      groups.putIfAbsent(str(line['department_name']), () => []).add(line);
    }
    Widget row(String label, String value, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w900 : FontWeight.w500))),
            Text(value, style: TextStyle(fontWeight: bold ? FontWeight.w900 : FontWeight.w600)),
          ]),
        );
    final i = invoice;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final g in groups.entries) ...[
          if (g.key.isNotEmpty) Text(g.key.toUpperCase(), style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w900)),
          for (final l in g.value) row('${intOf(l['quantity'])}× ${str(l['name'])}', formatRwf(intOf(l['subtotal_rwf']))),
          const SizedBox(height: 8),
        ],
        const Divider(),
        row('Subtotal', formatRwf(intOf(i['subtotal_rwf']))),
        if (intOf(i['delivery_fee_rwf']) > 0) row('Delivery', formatRwf(intOf(i['delivery_fee_rwf']))),
        if (intOf(i['discount_rwf']) > 0) row('Discount', '−${formatRwf(intOf(i['discount_rwf']))}'),
        for (final p in asJsonList(i['promotions'])) row(strOrNull(p['code']) != null ? 'Code ${p['code']}' : str(p['name']), '−${formatRwf(intOf(p['amount_rwf']))}'),
        if (intOf(i['loyalty_discount_rwf']) > 0) row('${intOf(i['loyalty_points_redeemed'])} points', '−${formatRwf(intOf(i['loyalty_discount_rwf']))}'),
        row('Total', formatRwf(intOf(i['total_rwf'])), bold: true),
        row('Paid', formatRwf(intOf(i['amount_paid_rwf']))),
        if (intOf(i['balance_due_rwf']) > 0) row('Still due', formatRwf(intOf(i['balance_due_rwf'])), bold: true),
      ]),
    );
  }
}

class _RefundSheet extends StatefulWidget {
  const _RefundSheet({required this.max});
  final int max;

  @override
  State<_RefundSheet> createState() => _RefundSheetState();
}

class _RefundSheetState extends State<_RefundSheet> {
  late final amount = TextEditingController(text: '${widget.max}');
  final reason = TextEditingController();
  String method = 'cash';

  @override
  void dispose() {
    amount.dispose();
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Refund', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          TextField(controller: amount, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Amount (RWF)'))),
          const SizedBox(height: 10),
          selectField<String>('Given back as', method, _methods, (v) => setState(() => method = v ?? 'cash')),
          const SizedBox(height: 10),
          TextField(controller: reason, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Why'))),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: toneColors(context, Tone.danger).foreground),
            onPressed: (int.tryParse(amount.text) ?? 0) <= 0
                ? null
                : () => Navigator.pop(context, <String, dynamic>{'amount_rwf': int.tryParse(amount.text) ?? 0, 'reason': reason.text.trim(), 'method': method}),
            child: const Text('Record refund'),
          ),
        ]),
      );
}

class _SplitSheet extends StatefulWidget {
  const _SplitSheet({required this.lines});
  final List<Json> lines;

  @override
  State<_SplitSheet> createState() => _SplitSheetState();
}

class _SplitSheetState extends State<_SplitSheet> {
  final picked = <String>{};

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('Tick what goes on the new bill.')),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final l in widget.lines)
                  CheckboxListTile(
                    value: picked.contains(str(l['id'])),
                    onChanged: (_) => setState(() => picked.contains(str(l['id'])) ? picked.remove(str(l['id'])) : picked.add(str(l['id']))),
                    title: Text('${intOf(l['quantity'])}× ${str(l['name'])}'),
                    subtitle: Text(formatRwf(intOf(l['subtotal_rwf']))),
                  ),
              ]),
            ),
            FilledButton(onPressed: picked.isEmpty ? null : () => Navigator.pop(context, picked.toList()), child: const Text('Make a separate bill')),
          ]),
        ),
      );
}

/// The cashier's till (the website's VendorCashierPage): open with a float,
/// close by counting the cash, and what each cashier took.
class CashierScreen extends ConsumerStatefulWidget {
  const CashierScreen({super.key});

  @override
  ConsumerState<CashierScreen> createState() => _CashierScreenState();
}

class _CashierScreenState extends ConsumerState<CashierScreen> with OpsPage {
  final float = TextEditingController();
  final counted = TextEditingController();
  Json? report;

  bool get _canSessions => ws.canIn('invoices.cashier_sessions') || ws.canIn('invoices.process_payment') || ws.canIn('invoices.cash');

  @override
  Duration? get every => const Duration(seconds: 20);

  @override
  Future<Object?> fetch() async {
    if (ws.canIn('invoices.cashier_reports')) {
      try {
        report = asJson(await api.get('/vendor/cashier/report'));
      } catch (_) {
        // The report is extra; the till still works without it.
      }
    }
    return _canSessions ? api.get('/vendor/cashier/sessions') : <String, dynamic>{'sessions': <Object>[], 'mine': null};
  }

  @override
  void dispose() {
    float.dispose();
    counted.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cashier till')),
      body: body((json) {
        final mine = json['mine'] is Map ? asJson(json['mine']) : null;
        final sessions = asJsonList(json['sessions']);
        final cashiers = asJsonList(report?['cashiers']);
        final small = Theme.of(context).textTheme.bodySmall;
        return [
          if (_canSessions)
            AppCard(
              padding: const EdgeInsets.all(14),
              child: mine != null
                  ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Icon(Icons.lock_open_rounded, size: 18, color: toneColors(context, Tone.success).foreground),
                        const SizedBox(width: 6),
                        Expanded(child: Text('Your till is open since ${whenLabel(mine['opened_at'])}', style: const TextStyle(fontWeight: FontWeight.w900))),
                      ]),
                      Text('Starting cash: ${formatRwf(intOf(mine['opening_float_rwf']))}', style: small),
                      const SizedBox(height: 10),
                      TextField(controller: counted, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Cash counted in the drawer (RWF)'))),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        icon: const Icon(Icons.lock_outline),
                        label: const Text('Close till'),
                        onPressed: busy.isNotEmpty || counted.text.trim().isEmpty
                            ? null
                            : () async {
                                final r = await run('close', () => api.post('/vendor/cashier/sessions/${Uri.encodeComponent(str(mine['id']))}/close', data: {'counted_cash_rwf': int.tryParse(counted.text) ?? 0}), success: 'Till closed.');
                                if (r != null) counted.clear();
                              },
                      ),
                    ])
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      TextField(controller: float, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Starting cash in the drawer (RWF)'))),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        icon: const Icon(Icons.lock_open_rounded),
                        label: const Text('Open my till'),
                        onPressed: busy.isNotEmpty
                            ? null
                            : () async {
                                final r = await run('open', () => api.post('/vendor/cashier/sessions', data: {'opening_float_rwf': int.tryParse(float.text) ?? 0}), success: 'Till opened.');
                                if (r != null) float.clear();
                              },
                      ),
                    ]),
            ),
          if (sessions.isNotEmpty) ...[
            const SizedBox(height: 14),
            const SectionHeader('Tills'),
            for (final s in sessions)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(str(s['cashier']), style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text('${whenLabel(s['opened_at'])} → ${s['closed_at'] != null ? whenLabel(s['closed_at']) : tr('open')}', style: small),
                        if (s['status'] == 'closed')
                          Text('Expected ${formatRwf(intOf(s['expected_cash_rwf']))} · counted ${formatRwf(intOf(s['counted_cash_rwf']))}', style: small),
                      ]),
                    ),
                    if (s['status'] == 'closed')
                      StatusChip(
                        label: intOf(s['difference_rwf']) == 0 ? 'Balanced' : '${intOf(s['difference_rwf']) > 0 ? '+' : '−'}${formatRwf(intOf(s['difference_rwf']).abs())}',
                        tone: intOf(s['difference_rwf']) == 0 ? Tone.success : Tone.warning,
                        dense: true,
                      )
                    else
                      const StatusChip(label: 'Open', tone: Tone.info, dense: true),
                  ]),
                ),
              ),
          ],
          if (report != null) ...[
            const SizedBox(height: 14),
            const SectionHeader('Last 30 days by cashier'),
            if (cashiers.isEmpty) const EmptyState(icon: Icons.payments_outlined, title: 'No payments yet'),
            for (final c in cashiers)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(str(c['cashier']), style: small),
                    Text(formatRwf(intOf(c['total_rwf'])), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                    Text(
                      '${intOf(c['payments'])} payments · ${asJson(c['by_method']).entries.map((e) => '${e.key} ${formatRwf(intOf(e.value))}').join(', ')}',
                      style: small,
                    ),
                  ]),
                ),
              ),
          ],
          if (!_canSessions && report == null) const EmptyState(icon: Icons.lock_outline, title: 'Your role cannot use the till'),
        ];
      }),
    );
  }
}
