import 'package:flutter/material.dart' hide Text;

import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'reservations_screen.dart' show rwandaTime;

const reportPeriods = {'daily': 'Day', 'weekly': 'Week', 'monthly': 'Month', 'yearly': 'Year'};

String _two(int n) => n.toString().padLeft(2, '0');
String _ymd(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// Today's date in Rwanda, YYYY-MM-DD (the website's `today()`).
String rwandaToday() => _ymd(rwandaTime(DateTime.now()));

/// Moves a YYYY-MM-DD date by one period (the website's `shift`).
String shiftPeriod(String date, String period, int step) {
  final d = DateTime.parse('${date}T12:00:00Z');
  final moved = switch (period) {
    'daily' => DateTime.utc(d.year, d.month, d.day + step, 12),
    'weekly' => DateTime.utc(d.year, d.month, d.day + 7 * step, 12),
    'monthly' => DateTime.utc(d.year, d.month + step, d.day, 12),
    'yearly' => DateTime.utc(d.year + step, d.month, d.day, 12),
    _ => d,
  };
  return _ymd(moved);
}

/// Day / Week / Month / Year, then the date with previous, next and "Now".
class PeriodPicker extends StatelessWidget {
  const PeriodPicker({super.key, required this.period, required this.date, required this.onChanged, this.arrows = true});

  final String period;
  final String date;
  final void Function(String period, String date) onChanged;
  final bool arrows;

  @override
  Widget build(BuildContext context) {
    final today = rwandaToday();
    final future = period == 'daily' && shiftPeriod(date, period, 1).compareTo(today) > 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, children: [
        for (final p in reportPeriods.entries) ChoiceChip(label: Text(p.value), selected: period == p.key, onSelected: (_) => onChanged(p.key, date)),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        if (arrows) IconButton(tooltip: trn('Previous'), onPressed: () => onChanged(period, shiftPeriod(date, period, -1)), icon: const Icon(Icons.chevron_left)),
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_today_outlined, size: 16),
          label: Text(date),
          onPressed: () async {
            final now = DateTime.parse(today);
            final picked = await showDatePicker(context: context, initialDate: DateTime.parse(date).isAfter(now) ? now : DateTime.parse(date), firstDate: DateTime(2020), lastDate: now);
            if (picked != null) onChanged(period, _ymd(picked));
          },
        ),
        if (arrows) IconButton(tooltip: trn('Next'), onPressed: future ? null : () => onChanged(period, shiftPeriod(date, period, 1)), icon: const Icon(Icons.chevron_right)),
        if (arrows) TextButton(onPressed: () => onChanged(period, today), child: const Text('Now')),
      ]),
    ]);
  }
}
