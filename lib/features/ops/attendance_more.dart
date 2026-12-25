import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'ops_kit.dart';
import 'period_picker.dart' show rwandaToday, shiftPeriod;
import 'reservations_screen.dart' show pickRwandaDateTime, rwandaClock, rwandaDay;

const _days = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const _week = [1, 2, 3, 4, 5, 6, 0];

String _hours(int minutes) => '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, '0')}';

/// "Register" on the attendance page (the website's AttendanceTab Register):
/// every clocking between two days, per employee and kind, with each
/// person's totals; add, correct or delete a clocking.
class AttendanceRegister extends ConsumerStatefulWidget {
  const AttendanceRegister({super.key});

  @override
  ConsumerState<AttendanceRegister> createState() => _AttendanceRegisterState();
}

class _AttendanceRegisterState extends ConsumerState<AttendanceRegister> with OpsPage {
  String _from = shiftPeriod(rwandaToday(), 'daily', -6);
  String _to = rwandaToday();
  String _staffId = '';
  String _status = '';
  List<Json> _people = [];

  static const _statuses = {
    '': 'Everything',
    'late': 'Came late',
    'early': 'Came early',
    'on_time': 'On time',
    'left_early': 'Left early',
    'overtime': 'Overtime',
    'unscheduled': 'Not scheduled',
  };

  @override
  Future<Object?> fetch() => api.get('/vendor/attendance', query: {
        'from': '${_from}T00:00:00+02:00',
        'to': '${_to}T23:59:00+02:00',
        if (_staffId.isNotEmpty) 'staff_id': _staffId,
        if (_status.isNotEmpty) 'status': _status,
      });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final board = asJson(await api.get('/vendor/attendance/board'));
        if (mounted) setState(() => _people = asJsonList(board['staff']));
      } catch (_) {}
    });
  }

  Future<void> _pickDay(bool from) async {
    final current = DateTime.parse(from ? _from : _to);
    final picked = await showDatePicker(context: context, initialDate: current, firstDate: DateTime(current.year - 2), lastDate: DateTime.parse(rwandaToday()));
    if (picked == null) return;
    final ymd = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    setState(() {
      if (from) {
        _from = ymd;
        if (_to.compareTo(ymd) < 0) _to = ymd;
      } else {
        _to = ymd;
        if (_from.compareTo(ymd) > 0) _from = ymd;
      }
    });
    load();
  }

  Future<void> _edit([Json? entry]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _EntryForm(entry: entry, people: _people, api: api),
    );
    if (saved == true) await load(silent: true);
  }

  Future<void> _delete(Json e) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text("${tr('Delete')} ${str(e['staff_name'])}${tr("'s clocking of")} ${rwandaDay(dateOrNull(e['clock_in_at']) ?? DateTime.now())}?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep it')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
        ],
      ),
    );
    if (sure == true) await run('del:${e['id']}', () => api.delete('/vendor/attendance/${Uri.encodeComponent(str(e['id']))}'), success: 'Clocking deleted.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return body((data) {
      final entries = asJsonList(data['entries']);
      final totals = asJsonList(data['totals']);
      return [
        for (final t in totals)
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(str(t['staff_name']), style: theme.textTheme.titleSmall),
              Text('${_hours(intOf(t['minutes']))} · ${intOf(t['days'])} ${intOf(t['days']) == 1 ? tr('day') : tr('days')}', style: muted),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (intOf(t['late']) > 0) StatusChip(label: '${intOf(t['late'])} ${tr('late')}', tone: Tone.danger, dense: true),
                if (intOf(t['left_early']) > 0) StatusChip(label: '${intOf(t['left_early'])} ${tr('left early')}', tone: Tone.warning, dense: true),
                if (intOf(t['overtime_minutes']) > 0) StatusChip(label: '${_hours(intOf(t['overtime_minutes']))} ${tr('overtime')}', tone: Tone.info, dense: true),
                if (intOf(t['late']) == 0 && intOf(t['left_early']) == 0) const StatusChip(label: 'Always on time', tone: Tone.success, dense: true),
              ]),
            ]),
          ),
        if (totals.isNotEmpty) const SizedBox(height: 8),
        if (entries.isEmpty) const EmptyState(icon: Icons.schedule_rounded, title: 'No clockings in these days'),
        for (final e in entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(str(e['staff_name']), style: theme.textTheme.titleSmall),
                    Text(rwandaDay(dateOrNull(e['clock_in_at']) ?? DateTime.now()), style: muted),
                    const SizedBox(height: 4),
                    Text(
                      '${tr('In')} ${rwandaClock(dateOrNull(e['clock_in_at']) ?? DateTime.now())}'
                      ' · ${dateOrNull(e['clock_out_at']) == null ? tr('Working') : '${tr('Out')} ${rwandaClock(dateOrNull(e['clock_out_at'])!)}'}'
                      '${intOf(e['minutes']) > 0 ? ' · ${_hours(intOf(e['minutes']))}' : ''}',
                    ),
                    if (str(e['expected_start']).isNotEmpty) Text('${tr('Scheduled')} ${str(e['expected_start'])}–${str(e['expected_end'])}', style: muted),
                    if (str(e['note']).isNotEmpty) Text(str(e['note']), style: muted),
                    if (str(e['edited_by']).isNotEmpty) Text('${tr('Corrected by')} ${str(e['edited_by'])}', style: muted),
                  ]),
                ),
                IconButton(tooltip: trn('Edit'), onPressed: busy.isNotEmpty ? null : () => _edit(e), icon: const Icon(Icons.edit_outlined)),
                IconButton(tooltip: trn('Delete'), color: theme.colorScheme.error, onPressed: busy.isNotEmpty ? null : () => _delete(e), icon: const Icon(Icons.delete_outline)),
              ]),
            ),
          ),
      ];
    }, header: [
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton(onPressed: () => _pickDay(true), child: Text('${tr('From')} $_from')),
        OutlinedButton(onPressed: () => _pickDay(false), child: Text('${tr('To')} $_to')),
        OutlinedButton.icon(
          onPressed: () async {
            final picked = await pickOne<String>(context, 'Employee', {'': 'Everyone', for (final p in _people) str(p['staff_id']): str(p['name'])});
            if (picked == null) return;
            setState(() => _staffId = picked);
            load();
          },
          icon: const Icon(Icons.person_outline, size: 18),
          label: Text(_staffId.isEmpty ? 'Everyone' : str(_people.where((p) => str(p['staff_id']) == _staffId).firstOrNull?['name'], 'Employee')),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            final picked = await pickOne<String>(context, 'Showing', _statuses);
            if (picked == null) return;
            setState(() => _status = picked);
            load();
          },
          icon: const Icon(Icons.filter_list_rounded, size: 18),
          label: Text(_statuses[_status]!),
        ),
        FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add, size: 18), label: const Text('Add clocking')),
      ]),
      const SizedBox(height: 12),
    ]);
  }
}

class _EntryForm extends StatefulWidget {
  const _EntryForm({required this.entry, required this.people, required this.api});
  final Json? entry;
  final List<Json> people;
  final dynamic api;

  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  late String _staffId = str(widget.entry?['staff_id']);
  late DateTime? _in = dateOrNull(widget.entry?['clock_in_at']);
  late DateTime? _out = dateOrNull(widget.entry?['clock_out_at']);
  late final _note = TextEditingController(text: str(widget.entry?['note']));
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final body = {'clock_in_at': _in!.toUtc().toIso8601String(), 'clock_out_at': _out?.toUtc().toIso8601String(), 'note': _note.text.trim()};
      final entry = widget.entry;
      if (entry != null) {
        await widget.api.patch('/vendor/attendance/${Uri.encodeComponent(str(entry['id']))}', data: body);
      } else {
        await widget.api.post('/vendor/attendance', data: {...body, 'staff_id': _staffId});
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final theme = Theme.of(context);
    final now = DateTime.now();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(entry != null ? "${tr('Correct')} ${str(entry['staff_name'])}${tr("'s clocking")}" : 'Add a clocking', style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          if (entry == null)
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await pickOne<String>(context, 'Employee', {for (final p in widget.people) str(p['staff_id']): str(p['name'])});
                if (picked != null) setState(() => _staffId = picked);
              },
              icon: const Icon(Icons.person_outline, size: 18),
              label: Text(_staffId.isEmpty ? 'Choose the employee' : str(widget.people.where((p) => str(p['staff_id']) == _staffId).firstOrNull?['name'])),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () async {
              final picked = await pickRwandaDateTime(context, _in ?? now);
              if (picked != null) setState(() => _in = picked);
            },
            icon: const Icon(Icons.login_rounded, size: 18),
            label: Text(_in == null ? 'Clocked in…' : '${tr('Clocked in')} ${rwandaDay(_in!)} ${rwandaClock(_in!)}'),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final picked = await pickRwandaDateTime(context, _out ?? _in ?? now);
                  if (picked != null) setState(() => _out = picked);
                },
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: Text(_out == null ? 'Clocked out (empty: still working)' : '${tr('Clocked out')} ${rwandaDay(_out!)} ${rwandaClock(_out!)}'),
              ),
            ),
            if (_out != null) IconButton(tooltip: trn('Still working'), onPressed: () => setState(() => _out = null), icon: const Icon(Icons.close)),
          ]),
          const SizedBox(height: 8),
          TextField(controller: _note, maxLength: 140, decoration: InputDecoration(labelText: trn('Note'), hintText: trn('e.g. Forgot to clock in'))),
          Text('On time, late or overtime is worked out again from their schedule.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy || _in == null || (entry == null && _staffId.isEmpty) ? null : _save, child: Text(_busy ? 'Saving…' : 'Save')),
        ]),
      ),
    );
  }
}

/// "Regular hours" on the attendance page (the website's RegularHours): each
/// person's usual week, the basis for "on time".
class RegularHours extends ConsumerStatefulWidget {
  const RegularHours({super.key});

  @override
  ConsumerState<RegularHours> createState() => _RegularHoursState();
}

class _RegularHoursState extends ConsumerState<RegularHours> with OpsPage {
  @override
  Future<Object?> fetch() => api.get('/vendor/work-hours');

  Future<void> _edit(Json member) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _HoursForm(member: member, api: api),
    );
    if (saved == true) await load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return body((data) {
      final staff = asJsonList(data['staff']);
      return [
        if (staff.isEmpty) const EmptyState(icon: Icons.groups_outlined, title: 'No employees yet'),
        for (final m in staff)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Flexible(child: Text(str(m['name']), style: theme.textTheme.titleSmall)),
                      if (m['is_active'] == false) ...[const SizedBox(width: 6), const StatusChip(label: 'Switched off', tone: Tone.neutral, dense: true)],
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      asJsonList(m['work_hours']).isEmpty
                          ? tr('No regular hours')
                          : [
                              for (final d in _week)
                                for (final h in asJsonList(m['work_hours']).where((x) => intOf(x['day']) == d)) '${tr(_days[d]).substring(0, 3)} ${str(h['start'])}–${str(h['end'])}',
                            ].join('\n'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ]),
                ),
                IconButton(tooltip: "${trn('Edit')} ${str(m['name'])}", onPressed: () => _edit(m), icon: const Icon(Icons.edit_outlined)),
              ]),
            ),
          ),
      ];
    }, header: [
      Text("Each person's usual week. Clocking in is compared with these hours, or with a dated shift (Schedules) on days that have one.", style: theme.textTheme.bodySmall),
      const SizedBox(height: 12),
    ]);
  }
}

class _HoursForm extends StatefulWidget {
  const _HoursForm({required this.member, required this.api});
  final Json member;
  final dynamic api;

  @override
  State<_HoursForm> createState() => _HoursFormState();
}

class _HoursFormState extends State<_HoursForm> {
  late final List<({int day, bool on, String start, String end})> _rows = [
    for (final day in _week)
      () {
        final h = asJsonList(widget.member['work_hours']).where((x) => intOf(x['day']) == day).firstOrNull;
        return (day: day, on: h != null, start: str(h?['start'], '07:00'), end: str(h?['end'], '15:00'));
      }(),
  ];
  bool _busy = false;

  void _set(int day, {bool? on, String? start, String? end}) => setState(() {
        final i = _rows.indexWhere((r) => r.day == day);
        final r = _rows[i];
        _rows[i] = (day: day, on: on ?? r.on, start: start ?? r.start, end: end ?? r.end);
      });

  Future<void> _time(int day, bool start) async {
    final r = _rows.firstWhere((r) => r.day == day);
    final parts = (start ? r.start : r.end).split(':');
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])));
    if (picked == null) return;
    final value = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    start ? _set(day, start: value) : _set(day, end: value);
  }

  Future<void> _save(List<Json> list) async {
    setState(() => _busy = true);
    try {
      await widget.api.put('/vendor/staff/${Uri.encodeComponent(str(widget.member['staff_id']))}/work-hours', data: {'work_hours': list});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = str(widget.member['name']);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text("$name${tr("'s regular hours")}", style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          for (final r in _rows)
            Row(children: [
              SizedBox(
                width: 150,
                child: CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: r.on,
                  onChanged: (v) => _set(r.day, on: v ?? false),
                  title: Text(_days[r.day]),
                ),
              ),
              TextButton(onPressed: r.on ? () => _time(r.day, true) : null, child: Text(r.start)),
              const Text('–'),
              TextButton(onPressed: r.on ? () => _time(r.day, false) : null, child: Text(r.end)),
            ]),
          TextButton(
            onPressed: () {
              final mon = _rows.firstWhere((r) => r.day == 1);
              for (final d in const [2, 3, 4, 5]) {
                _set(d, on: mon.on, start: mon.start, end: mon.end);
              }
            },
            child: const Text('Same as Monday for Tuesday to Friday'),
          ),
          Text('An end before the start runs past midnight (a night shift).', style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton(
                onPressed: _busy ? null : () => _save([for (final r in _rows) if (r.on) {'day': r.day, 'start': r.start, 'end': r.end}]),
                child: Text(_busy ? 'Saving…' : 'Save hours'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final sure = await showDialog<bool>(
                        context: context,
                        builder: (d) => AlertDialog(
                          title: Text("${tr('Clear')} $name${tr("'s regular hours?")}"),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep them')),
                            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Clear')),
                          ],
                        ),
                      );
                      if (sure == true) await _save(const []);
                    },
              child: const Text('Clear'),
            ),
          ]),
        ]),
      ),
    );
  }
}
