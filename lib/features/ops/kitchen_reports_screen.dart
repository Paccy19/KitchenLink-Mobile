import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'finance_screen.dart' show opsStat, opsStatGrid;
import 'ops_kit.dart';
import 'period_picker.dart';
import 'reservations_screen.dart' show rwandaTime;

const _fulfilment = {'delivery': 'Delivery', 'pickup': 'Takeaway', 'vendor_delivery': 'Kitchen delivery', 'dine_in': 'Dine-in'};

/// Reports (the website's VendorReportsPage): daily, weekly, monthly and yearly
/// reports. Finished periods are saved by the server when they end; the
/// current one is live. Department managers see only their departments.
class KitchenReportsScreen extends ConsumerStatefulWidget {
  const KitchenReportsScreen({super.key});

  @override
  ConsumerState<KitchenReportsScreen> createState() => _KitchenReportsScreenState();
}

class _KitchenReportsScreenState extends ConsumerState<KitchenReportsScreen> with OpsPage {
  String period = 'daily';
  String date = rwandaToday();
  String department = '';
  List<Json> saved = const [];

  Map<String, dynamic> get _query => {'period': period, 'date': date, if (department.isNotEmpty) 'department_id': department};

  @override
  Duration? get every => const Duration(seconds: 30);

  @override
  Future<Object?> fetch() async {
    final report = await api.get('/vendor/reports', query: _query);
    if (allowed('GET /vendor/reports/history')) {
      try {
        saved = asJsonList(asJson(await api.get('/vendor/reports/history', query: {'period': period}))['reports']);
      } catch (_) {
        // The saved list is extra; the report still shows.
      }
    }
    return report;
  }

  void _set({String? period, String? date, String? department}) {
    setState(() {
      this.period = period ?? this.period;
      this.date = date ?? this.date;
      this.department = department ?? this.department;
      data = null;
    });
    load();
  }

  @override
  Widget build(BuildContext context) {
    final canExport = allowed('GET /vendor/reports/pdf');
    return Scaffold(
      appBar: AppBar(title: const Text('Reports'), actions: [
        if (canExport)
          PopupMenuButton<String>(
            tooltip: trn('Download'),
            icon: const Icon(Icons.download_outlined),
            onSelected: (kind) => kind == 'pdf'
                ? saveDownload(context, api, '/vendor/reports/pdf', 'kitchenlink-$period-$date.pdf', query: _query, mimeType: 'application/pdf')
                : saveDownload(context, api, '/vendor/reports/export', 'kitchenlink-$period-$date.csv', query: _query, mimeType: 'text/csv'),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'pdf', child: Text('Download PDF')),
              PopupMenuItem(value: 'csv', child: Text('Download CSV')),
            ],
          ),
      ]),
      body: body(header: [
        PeriodPicker(period: period, date: date, onChanged: (p, d) => _set(period: p, date: d)),
        if (ws.canIn('reports.sales')) DepartmentChips(departments: ws.departments, value: department, onChanged: (v) => _set(department: v)),
        const SizedBox(height: 8),
      ], (report) => [
        ..._reportBody(context, report),
        if (allowed('GET /vendor/reports/history')) ..._saved(context),
      ]),
    );
  }

  List<Widget> _saved(BuildContext context) => [
        const SizedBox(height: 12),
        SectionHeader('Saved ${reportPeriods[period]!.toLowerCase()} reports'),
        if (saved.isEmpty)
          const EmptyState(icon: Icons.archive_outlined, title: 'None saved yet', message: 'A report is saved automatically at the end of each period.'),
        for (final r in saved)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: AppCard(
              padding: const EdgeInsets.all(10),
              onTap: () {
                final start = dateOrNull(r['start']);
                if (start == null) return;
                final t = rwandaTime(start);
                _set(date: '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}');
              },
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(str(r['label']), style: const TextStyle(fontWeight: FontWeight.w800)),
                    if (stringList(r['highlights']).isNotEmpty) Text(stringList(r['highlights']).first, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
                if (r['sales_rwf'] != null) Text(formatRwf(intOf(r['sales_rwf'])), style: const TextStyle(fontWeight: FontWeight.w900)),
              ]),
            ),
          ),
      ];
}

List<Widget> _reportBody(BuildContext context, Json report) {
  final s = asJson(report['summary']);
  final showMoney = s['sales_rwf'] != null;
  final small = Theme.of(context).textTheme.bodySmall;
  final change = asJson(report['change']);
  final series = asJsonList(report['series']);
  int metric(Json p) => intOf(showMoney ? p['sales_rwf'] : p['orders']);
  final maxSeries = series.fold<int>(1, (m, p) => metric(p) > m ? metric(p) : m);
  final departments = asJsonList(report['departments']);
  final maxDept = departments.fold<int>(1, (m, d) => intOf(d['sales_rwf']) > m ? intOf(d['sales_rwf']) : m);
  final payments = report['payments'] == null ? null : asJson(report['payments']);
  final inventory = asJson(report['inventory']);
  final customers = report['customers'] == null ? null : asJson(report['customers']);
  final staff = asJsonList(report['staff']);
  final live = boolOf(report['live']);
  Widget card(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            ...children,
          ]),
        ),
      );
  Widget line(String label, String value, {Color? color, bool indent = false}) => Padding(
        padding: EdgeInsets.only(left: indent ? 12 : 0, top: 2, bottom: 2),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: color))),
          Text(value, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
        ]),
      );
  final scheme = Theme.of(context).colorScheme;
  return [
    AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(str(asJson(report['period'])['label']), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
          StatusChip(label: live ? 'Live: period not finished' : boolOf(report['stored']) ? 'Saved report' : 'Final', tone: live ? Tone.warning : Tone.success, dense: true),
        ]),
        const SizedBox(height: 6),
        for (final h in stringList(report['highlights']))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.auto_awesome, size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(child: Text(h)),
            ]),
          ),
      ]),
    ),
    const SizedBox(height: 10),
    opsStatGrid([
      opsStat(context, tr('Sales'), s['sales_rwf'] == null ? '—' : formatRwf(intOf(s['sales_rwf'])),
          hint: change['sales_percent'] != null ? '${(doubleOrNull(change['sales_percent']) ?? 0) >= 0 ? '+' : ''}${change['sales_percent']}% vs ${str(asJson(report['previous'])['label'])}' : null),
      opsStat(context, tr('Orders'), '${intOf(s['orders_placed'])}', hint: '${intOf(s['orders_completed'])} ${tr('completed')} · ${intOf(s['orders_cancelled'])} ${tr('cancelled')}'),
      opsStat(context, tr('Average order'), s['average_order_rwf'] == null ? '—' : formatRwf(intOf(s['average_order_rwf'])), hint: '${intOf(s['items_sold'])} ${tr('items sold')}'),
      opsStat(context, tr('Ready in'), s['avg_prep_minutes'] != null ? '${s['avg_prep_minutes']} min' : '—', hint: strOrNull(s['busiest_hour']) != null ? '${tr('Busiest')} ${s['busiest_hour']}' : null),
    ]),
    const SizedBox(height: 4),
    if (series.isNotEmpty)
      card(showMoney ? tr('Sales over time') : tr('Orders over time'), [
        SizedBox(
          height: 140,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final p in series)
              Expanded(
                child: Tooltip(
                  message: '${str(p['key'])}: ${showMoney ? '${formatRwf(intOf(p['sales_rwf']))} · ' : ''}${intOf(p['orders'])} ${tr('orders')}',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Flexible(
                        child: FractionallySizedBox(
                          heightFactor: (metric(p) / maxSeries).clamp(0.03, 1.0),
                          child: Container(decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.55), borderRadius: const BorderRadius.vertical(top: Radius.circular(4)))),
                        ),
                      ),
                      if (series.length <= 12) Text(str(p['key']).length > 5 ? str(p['key']).substring(str(p['key']).length - 5) : str(p['key']), style: const TextStyle(fontSize: 9), maxLines: 1, overflow: TextOverflow.clip),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ]),
    card(tr('Departments'), [
      if (departments.isEmpty) Text('No sales yet.', style: small),
      for (final d in departments) ...[
        line(str(d['name']), formatRwf(intOf(d['sales_rwf']))),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: intOf(d['sales_rwf']) / maxDept, minHeight: 6)),
        ),
        Text('${intOf(d['items_sold'])} ${tr('items')} · ${intOf(d['orders'])} ${tr('orders')}${d['avg_prep_minutes'] != null ? ' · ${tr('ready in')} ${d['avg_prep_minutes']} min' : ''}', style: small),
        const SizedBox(height: 6),
      ],
    ]),
    card(tr('Best sellers'), [
      if (asJsonList(report['top_products']).isEmpty) Text('Nothing sold yet.', style: small),
      for (final (i, p) in asJsonList(report['top_products']).indexed) line('${i + 1}. ${str(p['name'])}${strOrNull(p['department']) != null ? ' · ${p['department']}' : ''}', '${intOf(p['quantity'])} · ${formatRwf(intOf(p['sales_rwf']))}'),
      if (stringList(report['not_sold']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${tr('Not sold')}: ${stringList(report['not_sold']).join(', ')}', style: small)),
    ]),
    card(tr('How customers ordered'), [
      for (final e in asJson(report['by_fulfillment']).entries)
        line(tr(_fulfilment[e.key] ?? e.key), '${intOf(asJson(e.value)['orders'])}${asJson(e.value)['sales_rwf'] != null ? ' · ${formatRwf(intOf(asJson(e.value)['sales_rwf']))}' : ''}'),
      if (asJson(report['by_fulfillment']).isEmpty) const Text('—'),
      if (asJsonList(report['tables']).isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('Tables', style: small?.copyWith(fontWeight: FontWeight.w900)),
        for (final t in asJsonList(report['tables']).take(6)) line(str(t['table']), t['sales_rwf'] != null ? formatRwf(intOf(t['sales_rwf'])) : '${intOf(t['orders'])} ${tr('orders')}'),
      ],
    ]),
    if (payments != null)
      card(tr('Money'), [
        line(tr('Taken in person'), formatRwf(intOf(payments['collected_in_person_rwf']))),
        for (final m in asJsonList(payments['collected_by_method'])) line(str(m['method']), formatRwf(intOf(m['amount_rwf'])), indent: true),
        line(tr('Paid in the app'), formatRwf(intOf(payments['paid_online_rwf']))),
        if (intOf(asJson(report['sales'])['commission_rwf']) > 0) line(tr('KitchenLink commission'), '−${formatRwf(intOf(asJson(report['sales'])['commission_rwf']))}'),
        line(tr('Refunded'), formatRwf(intOf(payments['refunded_in_person_rwf']) + intOf(payments['refunded_online_rwf']))),
        line(tr('Still unpaid'), formatRwf(intOf(payments['outstanding_rwf'])), color: intOf(payments['outstanding_rwf']) > 0 ? toneColors(context, Tone.warning).foreground : null),
      ]),
    card(tr('Stock'), [
      Text(boolOf(inventory['hidden']) ? tr('Not part of your role.') : '${intOf(inventory['movements'])} ${tr('changes')} · ${tr('value')} ${formatRwf(intOf(inventory['stock_value_rwf']))}'),
      for (final i in asJsonList(inventory['most_used']).take(5)) line(str(i['name']), '${i['used']} ${str(i['unit'])}'),
      if (asJsonList(inventory['low_stock']).isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('${tr('Low')}: ${asJsonList(inventory['low_stock']).map((i) => str(i['name'])).join(', ')}', style: TextStyle(fontWeight: FontWeight.w800, color: toneColors(context, Tone.warning).foreground)),
        ),
    ]),
    if (customers != null)
      card(tr('Customers'), [
        opsStatGrid([
          opsStat(context, tr('App customers'), '${intOf(customers['customers'])}'),
          opsStat(context, tr('New'), '${intOf(customers['new_customers'])}'),
          opsStat(context, tr('Returning'), '${intOf(customers['returning_customers'])}'),
          opsStat(context, tr('Table guests'), '${intOf(customers['table_guests'])}'),
        ]),
        for (final (i, c) in asJsonList(customers['top']).indexed) line('${i + 1}. ${str(c['name'])} · ${intOf(c['orders'])} ${intOf(c['orders']) == 1 ? tr('order') : tr('orders')}', formatRwf(intOf(c['spent_rwf']))),
      ]),
    if (staff.isNotEmpty)
      card(tr('Team'), [
        for (final m in staff)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(str(m['name']), style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${intOf(m['tickets_done'])} ${tr('tickets done')} · ${intOf(m['items_served'])} ${tr('items served')} · ${intOf(m['payments_taken'])} ${tr('payments')} · ${formatRwf(intOf(m['payments_rwf']))}', style: small),
            ]),
          ),
      ]),
    if (strOrNull(asJson(report['definitions'])['sales']) != null) Text(str(asJson(report['definitions'])['sales']), style: small),
  ];
}
