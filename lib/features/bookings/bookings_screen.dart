import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/components.dart';
import '../../i18n/kl_text.dart';

/// "YYYY-MM-DD" for a Kigali day [offset] days from today.
String _kigaliDay(int offset) => DateFormat('yyyy-MM-dd').format(DateTime.now().toUtc().add(Duration(hours: 2, days: offset)));

final bookingsRangeProvider = NotifierProvider.autoDispose<_Range, (String, String)>(_Range.new);

class _Range extends Notifier<(String, String)> {
  @override
  (String, String) build() => (_kigaliDay(0), _kigaliDay(30));
  void set(String from, String to) => state = (from, to);
}

/// What is booked and when (`GET /vendor/bookings`): tables in use now, table
/// bookings with their exact time and big events with their exact date. The
/// website's VendorBookingsPage.
final bookingsProvider = FutureProvider.autoDispose<Json>((ref) async {
  final (from, to) = ref.watch(bookingsRangeProvider);
  return asJson(await ref.read(apiClientProvider).get('/vendor/bookings', query: {'from': from, 'to': to}));
});

class BookingsScreen extends ConsumerWidget {
  const BookingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final data = ref.watch(bookingsProvider);
    final (from, to) = ref.watch(bookingsRangeProvider);
    Future<void> pick(bool isFrom) async {
      final current = DateTime.parse(isFrom ? from : to);
      final d = await showDatePicker(context: context, initialDate: current, firstDate: DateTime(2020), lastDate: DateTime(2100));
      if (d == null) return;
      final value = DateFormat('yyyy-MM-dd').format(d);
      ref.read(bookingsRangeProvider.notifier).set(isFrom ? value : from, isFrom ? (value.compareTo(to) > 0 ? value : to) : value);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Bookings')),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(bookingsProvider),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Text('Tables in use now, booked tables and big events, with their exact times. You are reminded an hour before a table and a day before an event.',
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () => pick(true), icon: const Icon(Icons.event_outlined, size: 18), label: Text('From $from'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(onPressed: () => pick(false), icon: const Icon(Icons.event_outlined, size: 18), label: Text('To $to'))),
          ]),
          const SizedBox(height: 12),
          ...data.when(
            loading: () => [const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))],
            error: (e, _) => [ErrorState(error: e, onRetry: () => ref.invalidate(bookingsProvider))],
            data: (json) => _body(context, theme, json),
          ),
        ]),
      ),
    );
  }

  List<Widget> _body(BuildContext context, ThemeData theme, Json json) {
    final sections = asJson(json['sections']);
    final inUse = asJsonList(json['tables_in_use']);
    final rows = <(DateTime, Widget)>[
      for (final r in asJsonList(json['reservations']))
        if (dateOrNull(r['starts_at']) != null) (dateOrNull(r['starts_at'])!.toLocal(), _table(theme, r)),
      for (final e in asJsonList(json['events']))
        if (dateOrNull(e['event_at']) != null) (dateOrNull(e['event_at'])!.toLocal(), _event(context, theme, e)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final out = <Widget>[];
    if (boolOf(sections['tables'])) {
      out.add(AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Tables in use now (${inUse.length})', style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          if (inUse.isEmpty) Text('No table is in use right now.', style: theme.textTheme.bodySmall),
          for (final t in inUse)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Text(str(asJson(t['table'])['label']), style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    [
                      'since ${formatTime(dateOrNull(t['since'])?.toLocal())}',
                      if (t['guests'] != null) '${intOf(t['guests'])} guests',
                      str(t['customer_name']),
                      if (str(t['server_name']).isNotEmpty) 'Server: ${str(t['server_name'])}',
                    ].where((s) => s.isNotEmpty).join(' · '),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                if (boolOf(t['booked'])) const StatusChip(label: 'Booked', tone: Tone.success, dense: true),
              ]),
            ),
        ]),
      ));
      out.add(const SizedBox(height: 12));
    }
    if (rows.isEmpty) {
      out.add(const SizedBox(height: 220, child: EmptyState(icon: Icons.event_available_outlined, title: 'Nothing booked in these dates', message: 'Table bookings and big events show here, day by day.')));
      return out;
    }
    String? day;
    for (final (at, widget) in rows) {
      final label = DateFormat('EEEE d MMMM').format(at);
      if (label != day) {
        day = label;
        out.add(Padding(padding: const EdgeInsets.fromLTRB(2, 10, 2, 6), child: Text(label.toUpperCase(), style: theme.textTheme.labelMedium)));
      }
      out.add(widget);
      out.add(const SizedBox(height: 8));
    }
    return out;
  }

  Widget _table(ThemeData theme, Json r) => AppCard(
        child: Row(children: [
          SizedBox(width: 56, child: Text(formatTime(dateOrNull(r['starts_at'])?.toLocal()), style: theme.textTheme.titleMedium)),
          const Icon(Icons.table_restaurant_outlined, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${str(r['name'])} · ${intOf(r['party_size'])} guests', style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(
                [
                  r['table'] is Map ? 'Table ${str(asJson(r['table'])['label'])}' : 'No table yet',
                  'until ${formatTime(dateOrNull(r['ends_at'])?.toLocal())}',
                  str(r['phone']),
                  str(r['special_requests']),
                ].where((s) => s.isNotEmpty).join(' · '),
                style: theme.textTheme.bodySmall,
              ),
            ]),
          ),
          StatusChip(label: str(r['status']), tone: r['status'] == 'pending' ? Tone.warning : Tone.success, dense: true),
        ]),
      );

  Widget _event(BuildContext context, ThemeData theme, Json e) => AppCard(
        onTap: () => context.push('/orders/${e['order_id']}'),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 56, child: Text(formatTime(dateOrNull(e['event_at'])?.toLocal()), style: theme.textTheme.titleMedium)),
          const Icon(Icons.celebration_outlined, size: 20, color: Color(0xFFE07B0C)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Big event · ${intOf(e['guests'])} guests · ${str(e['package_name'], 'Event')}', style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(
                [
                  str(e['customer_name'], 'Customer'),
                  str(e['customer_phone']),
                  e['fulfillment'] == 'pickup' ? 'Customer collects' : str(e['venue'], 'Delivered to the venue'),
                ].where((s) => s.isNotEmpty).join(' · '),
                style: theme.textTheme.bodySmall,
              ),
              Text(
                '${str(e['order_number'])} · ${formatRwf(intOf(e['total_rwf']))}${intOf(e['balance_rwf']) > 0 ? ' · balance ${formatRwf(intOf(e['balance_rwf']))} not paid yet' : ' · fully paid'}',
                style: theme.textTheme.bodySmall?.copyWith(color: intOf(e['balance_rwf']) > 0 ? Colors.amber.shade800 : const Color(0xFF047857)),
              ),
            ]),
          ),
        ]),
      );
}
