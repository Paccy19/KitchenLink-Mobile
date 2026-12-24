import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'floor_screens.dart' show selectField;
import 'ops_kit.dart';
import 'period_picker.dart';

String _signed(int v) => v < 0 ? '−${formatRwf(-v)}' : formatRwf(v);

/// A small figure card (the website's `Stat`).
Widget opsStat(BuildContext context, String label, String value, {String? hint, bool warn = false}) => AppCard(
  color: warn ? toneColors(context, Tone.warning).background : null,
  padding: const EdgeInsets.all(10),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
      Text(
        value,
        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      if (hint != null && hint.isNotEmpty) Text(hint, style: Theme.of(context).textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
    ],
  ),
);

/// Two stats per row.
Widget opsStatGrid(List<Widget> stats) => Column(
  children: [
    for (var i = 0; i < stats.length; i += 2)
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: stats[i]),
              const SizedBox(width: 6),
              Expanded(child: i + 1 < stats.length ? stats[i + 1] : const SizedBox.shrink()),
            ],
          ),
        ),
      ),
  ],
);

/// Finance (the website's VendorFinancePage): profit and loss, expenses and every money movement.
class FinanceScreen extends ConsumerStatefulWidget {
  const FinanceScreen({super.key});

  @override
  ConsumerState<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends ConsumerState<FinanceScreen> {
  String? tab;

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    final tabs = {
      if (ws.canIn('finance.profit_loss')) 'pnl': 'Profit & loss',
      if (ws.canIn('finance.expenses_view')) 'expenses': 'Expenses',
      if (ws.canIn('finance.transactions')) 'transactions': 'Money in & out',
    };
    final current = tabs.containsKey(tab) ? tab! : (tabs.isEmpty ? 'expenses' : tabs.keys.first);
    return Scaffold(
      appBar: AppBar(title: const Text('Finance')),
      body: Column(
        children: [
          if (tabs.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: SizedBox(
                width: double.infinity,
                child: Segments<String>(value: current, options: tabs, onChanged: (v) => setState(() => tab = v)),
              ),
            ),
          Expanded(
            child: switch (current) {
              'pnl' => const _ProfitLoss(),
              'transactions' => const _Transactions(),
              _ => const _Expenses(),
            },
          ),
        ],
      ),
    );
  }
}

class _ProfitLoss extends ConsumerStatefulWidget {
  const _ProfitLoss();

  @override
  ConsumerState<_ProfitLoss> createState() => _ProfitLossState();
}

class _ProfitLossState extends ConsumerState<_ProfitLoss> with OpsPage {
  String period = 'monthly';
  String date = rwandaToday();

  @override
  Future<Object?> fetch() => api.get('/vendor/finance/profit-loss', query: {'period': period, 'date': date});

  @override
  Widget build(BuildContext context) => body(
    header: [
      PeriodPicker(
        period: period,
        date: date,
        arrows: false,
        onChanged: (p, d) {
          setState(() {
            period = p;
            date = d;
            data = null;
          });
          load();
        },
      ),
      const SizedBox(height: 8),
    ],
    (json) {
      final revenue = asJson(json['revenue']);
      final costs = asJson(json['costs']);
      final profit = intOf(json['profit_rwf']);
      Widget row(String label, int value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w900 : FontWeight.w500)),
            ),
            Text(
              _signed(value),
              style: TextStyle(fontWeight: bold ? FontWeight.w900 : FontWeight.w700, color: value < 0 ? toneColors(context, Tone.danger).foreground : null),
            ),
          ],
        ),
      );
      return [
        opsStatGrid([
          opsStat(context, tr('Revenue'), formatRwf(intOf(revenue['total_rwf'])), hint: str(asJson(json['period'])['label'])),
          opsStat(context, tr('Expenses'), formatRwf(intOf(costs['expenses_rwf']))),
          opsStat(context, tr('Commission & refunds'), formatRwf(intOf(costs['commission_rwf']) + intOf(costs['refunds_rwf']))),
          opsStat(context, tr('Profit'), _signed(profit), hint: json['margin_percent'] != null ? '${json['margin_percent']}% ${tr('margin')}' : null, warn: profit < 0),
        ]),
        const SizedBox(height: 8),
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row(tr('Food sales'), intOf(revenue['food_rwf'])),
              if (intOf(revenue['own_delivery_fees_rwf']) > 0) row(tr('Delivery fees (deliveries you made)'), intOf(revenue['own_delivery_fees_rwf'])),
              row(tr('KitchenLink commission'), -intOf(costs['commission_rwf'])),
              row(tr('Refunds'), -intOf(costs['refunds_rwf'])),
              for (final e in asJsonList(costs['expenses_by_category'])) row('${tr('Expense')}: ${str(e['category'])}', -intOf(e['total_rwf'])),
              const Divider(),
              row(tr('Profit'), profit, bold: true),
              if (strOrNull(json['note']) != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(str(json['note']), style: Theme.of(context).textTheme.bodySmall),
                ),
            ],
          ),
        ),
      ];
    },
  );
}

class _Expenses extends ConsumerStatefulWidget {
  const _Expenses();

  @override
  ConsumerState<_Expenses> createState() => _ExpensesState();
}

class _ExpensesState extends ConsumerState<_Expenses> with OpsPage {
  @override
  Future<Object?> fetch() => api.get('/vendor/finance/expenses', query: {'limit': 100});

  Future<void> _edit(Json expense) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ExpenseForm(expense: expense, categories: stringList(data?['categories']), departments: ws.departments),
    );
    if (saved == true) {
      await load(silent: true);
      if (mounted) showSuccess(context, 'Expense saved.');
    }
  }

  @override
  Widget build(BuildContext context) => body(
    header: [
      if (ws.canIn('finance.expenses_record'))
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(onPressed: () => _edit(const {}), icon: const Icon(Icons.add, size: 18), label: const Text('Record expense')),
        ),
    ],
    (json) {
      final rows = asJsonList(json['expenses']);
      final small = Theme.of(context).textTheme.bodySmall;
      return [
        Text('${tr('Last 30 days')}: ${formatRwf(intOf(json['total_rwf']))}', style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        if (asJsonList(json['by_category']).isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final c in asJsonList(json['by_category'])) Chip(label: Text('${str(c['category'])}: ${formatRwf(intOf(c['total_rwf']))}'), visualDensity: VisualDensity.compact)],
          ),
        const SizedBox(height: 8),
        if (rows.isEmpty) const EmptyState(icon: Icons.account_balance_outlined, title: 'No expenses recorded'),
        for (final e in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: AppCard(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${str(e['category'])}${strOrNull(e['description']) != null ? ' · ${e['description']}' : ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text(
                          [
                            whenLabel(e['date']),
                            str(e['payment_method']),
                            str(e['recorded_by']),
                            if (boolOf(e['from_purchase_order'])) tr('from a purchase order'),
                          ].where((s) => s.isNotEmpty).join(' · '),
                          style: small,
                        ),
                      ],
                    ),
                  ),
                  Text(formatRwf(intOf(e['amount_rwf'])), style: const TextStyle(fontWeight: FontWeight.w900)),
                  if (ws.canIn('finance.expenses_edit') && !boolOf(e['from_purchase_order']))
                    IconButton(tooltip: trn('Edit'), onPressed: () => _edit(e), icon: const Icon(Icons.edit_outlined, size: 20)),
                  if (ws.canIn('finance.expenses_delete'))
                    IconButton(
                      tooltip: trn('Delete'),
                      color: toneColors(context, Tone.danger).foreground,
                      onPressed: busy.isNotEmpty
                          ? null
                          : () async {
                              if (await confirm(
                                context,
                                title: 'Delete this expense?',
                                message: '${str(e['category'])} · ${formatRwf(intOf(e['amount_rwf']))}',
                                confirmLabel: 'Delete',
                                destructive: true,
                              )) {
                                await run(str(e['id']), () => api.delete('/vendor/finance/expenses/${Uri.encodeComponent(str(e['id']))}'), success: 'Deleted.');
                              }
                            },
                      icon: const Icon(Icons.delete_outline, size: 20),
                    ),
                ],
              ),
            ),
          ),
      ];
    },
  );
}

class _ExpenseForm extends ConsumerStatefulWidget {
  const _ExpenseForm({required this.expense, required this.categories, required this.departments});
  final Json expense;
  final List<String> categories;
  final List<Json> departments;

  @override
  ConsumerState<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<_ExpenseForm> {
  Json get e => widget.expense;
  late String date = (strOrNull(e['date']) ?? rwandaToday()).substring(0, 10);
  late final amount = TextEditingController(text: e['amount_rwf'] == null ? '' : '${intOf(e['amount_rwf'])}');
  late final category = TextEditingController(text: strOrNull(e['category']) ?? (widget.categories.isEmpty ? 'Other' : widget.categories.first));
  late final description = TextEditingController(text: str(e['description']));
  late final reference = TextEditingController(text: str(e['reference']));
  late String method = strOrNull(e['payment_method']) ?? 'cash';
  late String department = str(e['department_id']);
  bool busy = false;
  bool more = false;

  @override
  void dispose() {
    for (final c in [amount, category, description, reference]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => busy = true);
    final api = ref.read(apiClientProvider);
    final body = {
      'date': date,
      'category': category.text.trim(),
      'description': description.text.trim(),
      'amount_rwf': int.tryParse(amount.text) ?? 0,
      'payment_method': method,
      'department_id': department.isEmpty ? null : department,
      'reference': reference.text.trim(),
    };
    try {
      final id = strOrNull(e['id']);
      if (id != null) {
        await api.patch('/vendor/finance/expenses/${Uri.encodeComponent(id)}', data: body);
      } else {
        await api.post('/vendor/finance/expenses', data: body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (err) {
      if (mounted) await reportFailure(context, err);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const methods = {'cash': 'Cash', 'mobile_money': 'Mobile Money', 'card': 'Card', 'bank': 'Bank transfer', 'other': 'Other'};
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strOrNull(e['id']) != null ? 'Edit expense' : 'Record an expense', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: amount,
              autofocus: true,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: trn('Amount (RWF)')),
            ),
            const SizedBox(height: 10),
            Autocomplete<String>(
              initialValue: TextEditingValue(text: category.text),
              optionsBuilder: (v) => widget.categories.where((c) => c.toLowerCase().contains(v.text.toLowerCase())),
              onSelected: (v) => category.text = v,
              fieldViewBuilder: (context, controller, focus, _) => TextField(
                controller: controller,
                focusNode: focus,
                onChanged: (v) => category.text = v,
                decoration: InputDecoration(labelText: trn('Category')),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: description,
              decoration: InputDecoration(labelText: trn('What for')),
            ),
            const SizedBox(height: 10),
            selectField<String>('Paid with', method, methods, (v) => setState(() => method = v ?? method)),
            TextButton(onPressed: () => setState(() => more = !more), child: Text(more ? 'Fewer details' : 'More details (optional)')),
            if (more) ...[
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text('${tr('Date')}: $date'),
                onPressed: () async {
                  final picked = await showDatePicker(context: context, initialDate: DateTime.parse(date), firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 1)));
                  if (picked != null) setState(() => date = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}');
                },
              ),
              const SizedBox(height: 10),
              if (widget.departments.isNotEmpty) ...[
                selectField<String>('Department (optional)', department, {
                  '': 'Whole kitchen',
                  for (final d in widget.departments) str(d['id']): str(d['name']),
                }, (v) => setState(() => department = v ?? '')),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: reference,
                decoration: InputDecoration(labelText: trn('Reference (optional)')),
              ),
              const SizedBox(height: 10),
            ],
            FilledButton(onPressed: busy || (int.tryParse(amount.text) ?? 0) <= 0 ? null : _save, child: const Text('Save')),
          ],
        ),
      ),
    );
  }
}

class _Transactions extends ConsumerStatefulWidget {
  const _Transactions();

  @override
  ConsumerState<_Transactions> createState() => _TransactionsState();
}

class _TransactionsState extends ConsumerState<_Transactions> with OpsPage {
  @override
  Future<Object?> fetch() => api.get('/vendor/finance/transactions');

  @override
  Widget build(BuildContext context) => body((json) {
    final totals = asJson(json['totals']);
    final rows = asJsonList(json['transactions']);
    final small = Theme.of(context).textTheme.bodySmall;
    return [
      opsStatGrid([opsStat(context, tr('In (30 days)'), formatRwf(intOf(totals['in_rwf']))), opsStat(context, tr('Out (30 days)'), formatRwf(intOf(totals['out_rwf'])))]),
      const SizedBox(height: 6),
      if (rows.isEmpty) const EmptyState(icon: Icons.account_balance_outlined, title: 'No money movements yet'),
      for (final t in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: AppCard(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${t['kind'] == 'payment'
                            ? tr('Payment')
                            : t['kind'] == 'refund'
                            ? tr('Refund')
                            : tr('Expense')} · ${str(t['label'])}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        [whenLabel(t['at']), '${str(t['method'])}${t['channel'] == 'online' ? ' (${tr('app')})' : ''}', str(t['reference']), str(t['by'])].where((s) => s.isNotEmpty).join(' · '),
                        style: small,
                      ),
                    ],
                  ),
                ),
                Text(
                  _signed(intOf(t['amount_rwf'])),
                  style: TextStyle(fontWeight: FontWeight.w900, color: toneColors(context, intOf(t['amount_rwf']) < 0 ? Tone.danger : Tone.success).foreground),
                ),
              ],
            ),
          ),
        ),
    ];
  });
}
