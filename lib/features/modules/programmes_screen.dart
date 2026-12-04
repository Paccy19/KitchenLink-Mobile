import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/uploads.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/feedback.dart';
import '../../core/widgets/pickers.dart';
import '../workspace/workspace.dart';
import 'module_common.dart';

const _cohortTone = {
  'published': Tone.info,
  'applications_open': Tone.success,
  'applications_closed': Tone.warning,
  'cancelled': Tone.danger,
};
const _appTone = {'pending': Tone.warning, 'under_review': Tone.info, 'approved': Tone.success, 'rejected': Tone.danger};
const _partTone = {'enrolled': Tone.info, 'in_progress': Tone.warning, 'completed': Tone.success};
const _cohortStatuses = [
  ('draft', 'Draft'),
  ('published', 'Published'),
  ('applications_open', 'Applications open'),
  ('applications_closed', 'Applications closed'),
  ('in_progress', 'In progress'),
  ('completed', 'Completed'),
  ('cancelled', 'Cancelled'),
];
const _appStatuses = ['pending', 'under_review', 'approved', 'rejected', 'waitlisted', 'withdrawn'];
const _partStatuses = ['enrolled', 'in_progress', 'completed', 'withdrawn'];

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).replaceAll('_', ' ');
String _isoDay(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Programmes & cohorts (module): what the kitchen offers, each intake, the
/// people who applied and the people taking part. The website's VendorProgrammesPage.
class ProgrammesScreen extends ConsumerStatefulWidget {
  const ProgrammesScreen({super.key, this.initialTab});
  final String? initialTab;

  @override
  ConsumerState<ProgrammesScreen> createState() => _ProgrammesScreenState();
}

class _ProgrammesScreenState extends ConsumerState<ProgrammesScreen> {
  String? _tab;

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value;
    bool can(String p) => ws?.can(p) ?? true;
    final tabs = [
      ('programmes', 'Programmes & cohorts'),
      if (can('programmes.applications') || can('programmes.view')) ('applications', 'Applications'),
      if (can('programmes.participants') || can('programmes.view') || can('programmes.attendance')) ('participants', 'Participants'),
      if (can('programmes.attendance') || can('programmes.view')) ('attendance', 'Attendance'),
    ];
    final tab = _tab ?? widget.initialTab ?? 'programmes';
    return Scaffold(
      appBar: AppBar(title: const Text('Programmes')),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('Training, classes and workshops: dates, applications and the people taking part.', style: Theme.of(context).textTheme.bodySmall),
        ),
        PillTabs(tabs: tabs, selected: tab, onSelect: (t) => setState(() => _tab = t)),
        Expanded(
          child: switch (tab) {
            'applications' => const _ApplicationsTab(),
            'participants' => const _ParticipantsTab(),
            'attendance' => const _AttendanceTab(),
            _ => const _ProgrammesTab(),
          },
        ),
      ]),
    );
  }
}

Widget _loading() => const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));

// ---------------------------------------------------------------- programmes & cohorts

class _ProgrammesTab extends ConsumerWidget {
  const _ProgrammesTab();
  static const _key = '/vendor/programmes';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final canManage = ref.watch(workspaceProvider).value?.can('programmes.manage') ?? false;
    final data = ref.watch(moduleGetProvider(_key));
    void reload() => ref.invalidate(moduleGetProvider(_key));
    Future<void> edit(Json p, List<String> types) async {
      final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => ProgrammeFormScreen(programme: p, types: types)));
      if (saved == true) reload();
    }

    return RefreshIndicator(
      onRefresh: () async => reload(),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        ...data.when(
          loading: () => [_loading()],
          error: (e, _) => [ErrorState(error: e, onRetry: reload)],
          data: (json) {
            final types = stringList(json['types']);
            final list = asJsonList(json['programmes']);
            return [
              if (canManage) FilledButton.icon(onPressed: () => edit(const {}, types), icon: const Icon(Icons.add), label: const Text('New programme')),
              const SizedBox(height: 12),
              if (list.isEmpty)
                const SizedBox(height: 260, child: EmptyState(icon: Icons.school_outlined, title: 'No programmes yet', message: 'Create one (e.g. Barista Training), then open cohorts for it.')),
              for (final p in list) ...[
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      AppImage(url: str(p['cover_image_url']), width: 60, height: 60, radius: 14),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(str(p['title']), style: theme.textTheme.titleMedium),
                          Text(
                            [str(p['type']), str(p['duration_text']), if (p['price_rwf'] != null) formatRwf(intOf(p['price_rwf']))].where((s) => s.isNotEmpty).join(' · '),
                            style: theme.textTheme.bodySmall,
                          ),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      StatusChip(label: str(p['status_label'], _cap(str(p['status']))), tone: p['status'] == 'published' ? Tone.success : Tone.neutral, dense: true),
                      StatusChip(label: '${intOf(p['cohort_count'])} cohort${intOf(p['cohort_count']) == 1 ? '' : 's'}', dense: true),
                      if (intOf(p['open_cohorts']) > 0) StatusChip(label: '${intOf(p['open_cohorts'])} taking applications', tone: Tone.success, dense: true),
                    ]),
                    const SizedBox(height: 6),
                    Text(
                      p['status'] != 'published'
                          ? 'Hidden: customers can’t see it or apply. Edit it and choose Published.'
                          : intOf(p['open_cohorts']) > 0
                              ? 'Customers can apply from your kitchen page.'
                              : intOf(p['cohort_count']) == 0
                                  ? 'Customers can apply now; their applications go to a “Next intake” you date later.'
                                  : 'No cohort is taking applications: open one under Cohorts (status “Applications open”).',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CohortsScreen(programmeId: str(p['id']))));
                            reload();
                          },
                          icon: const Icon(Icons.calendar_month_outlined, size: 18),
                          label: const Text('Cohorts'),
                        ),
                      ),
                      if (canManage) ...[
                        const SizedBox(width: 8),
                        OutlinedButton.icon(onPressed: () => edit(p, types), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Edit')),
                      ],
                    ]),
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

class ProgrammeFormScreen extends ConsumerStatefulWidget {
  const ProgrammeFormScreen({super.key, required this.programme, this.types = const []});
  final Json programme;
  final List<String> types;

  @override
  ConsumerState<ProgrammeFormScreen> createState() => _ProgrammeFormScreenState();
}

class _ProgrammeFormScreenState extends ConsumerState<ProgrammeFormScreen> {
  late final Json p = widget.programme;
  late final bool isNew = str(p['id']).isEmpty;
  late final _c = {
    for (final k in ['title', 'type', 'description', 'duration_text', 'instructor', 'location']) k: TextEditingController(text: str(p[k])),
    'price_rwf': TextEditingController(text: p['price_rwf'] == null ? '' : '${p['price_rwf']}'),
    'application_fee_rwf': TextEditingController(text: '${intOf(p['application_fee_rwf'])}'),
  };
  late String _status = str(p['status'], 'published');
  late final List<Map<String, dynamic>> _questions = [
    for (final q in asJsonList(p['questions']))
      {
        'id': q['id'],
        'label': TextEditingController(text: str(q['label'])),
        'kind': str(q['kind'], 'text'),
        'required': boolOf(q['required']),
        'options': TextEditingController(text: stringList(q['options']).join(', ')),
      },
  ];
  PickedUpload? _photo;
  bool _busy = false;

  Future<void> _save() async {
    if (_c['title']!.text.trim().isEmpty) {
      showError(context, 'Give the programme a title.');
      return;
    }
    setState(() => _busy = true);
    final price = _c['price_rwf']!.text.trim();
    final body = <String, dynamic>{
      for (final k in ['title', 'type', 'description', 'duration_text', 'instructor', 'location']) k: _c[k]!.text.trim(),
      // An empty price is sent as '' so it also clears when the form goes as multipart.
      'price_rwf': price.isEmpty ? '' : (numOrNull(price) ?? 0),
      'application_fee_rwf': numOrNull(_c['application_fee_rwf']!.text) ?? 0,
      'status': _status,
      'questions': [
        for (final q in _questions)
          if ((q['label'] as TextEditingController).text.trim().isNotEmpty)
            {
              if (q['id'] != null) 'id': q['id'],
              'label': (q['label'] as TextEditingController).text.trim(),
              'kind': q['kind'],
              'required': q['required'],
              'options': q['kind'] == 'choice'
                  ? (q['options'] as TextEditingController).text.split(',').map((o) => o.trim()).where((o) => o.isNotEmpty).toList()
                  : <String>[],
            },
      ],
    };
    final api = ref.read(apiClientProvider);
    final ok = await runAction(context, () => sendWithImage(api, isNew ? 'POST' : 'PATCH', isNew ? '/vendor/programmes' : '/vendor/programmes/${p['id']}', body, _photo));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok != null) Navigator.pop(context, true);
  }

  Future<void> _archive() async {
    final yes = await confirm(context, title: 'Archive ${str(p['title'])}?', message: 'Its cohorts, applications and participants are kept.', confirmLabel: 'Archive', destructive: true);
    if (!yes || !mounted) return;
    final ok = await runAction(context, () => ref.read(apiClientProvider).delete('/vendor/programmes/${p['id']}'));
    if (ok != null && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget field(String key, String label, {String? hint, String? helper, bool number = false, int lines = 1}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: _c[key],
            maxLines: lines,
            keyboardType: number ? TextInputType.number : null,
            decoration: InputDecoration(labelText: trn(label), hintText: trn(hint), helperText: trn(helper)),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? 'New programme' : 'Edit ${str(p['title'])}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        field('title', 'Title', hint: 'Barista Training', helper: 'The only thing you must fill in.'),
        field('type', 'Type (optional)', helper: widget.types.isEmpty ? 'Your own word for it: training, class, internship…' : 'For example: ${widget.types.take(3).join(', ')}'),
        field('duration_text', 'Duration (optional)', hint: '6 weeks'),
        field('price_rwf', 'Price (RWF, optional)', number: true),
        field('application_fee_rwf', 'Application fee (RWF, optional)', number: true),
        field('instructor', 'Instructor (optional)'),
        field('location', 'Location (optional)'),
        DropdownButtonFormField<String>(
          initialValue: _status,
          decoration:  InputDecoration(labelText: trn('Visible to customers')),
          items: const [
            DropdownMenuItem(value: 'published', child: Text('Published: customers see it and apply')),
            DropdownMenuItem(value: 'draft', child: Text('Draft (hidden)')),
            DropdownMenuItem(value: 'archived', child: Text('Archived')),
          ],
          onChanged: (v) => setState(() => _status = v ?? 'published'),
        ),
        const SizedBox(height: 12),
        field('description', 'Description (optional)', lines: 3),
        ImagePickerBox(
          picked: _photo,
          existingWidget: str(p['cover_image_url']).isEmpty ? null : AppImage(url: str(p['cover_image_url']), width: double.infinity, height: 160),
          label: 'Cover photo (optional)',
          onTap: () async {
            final file = await chooseImage(context, ref.read(mediaPickerProvider));
            if (file != null) setState(() => _photo = file);
          },
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Text('Extra application questions (optional)', style: theme.textTheme.titleSmall)),
          TextButton.icon(
            onPressed: () => setState(() => _questions.add({
                  'id': null,
                  'label': TextEditingController(),
                  'kind': 'text',
                  'required': false,
                  'options': TextEditingController(),
                })),
            icon: const Icon(Icons.add),
            label: const Text('Add'),
          ),
        ]),
        Text('Applicants always give their name, phone or email, location and notes. A question left empty is not asked.', style: theme.textTheme.bodySmall),
        for (final q in _questions)
          AppCard(
            child: Column(children: [
              TextField(controller: q['label'] as TextEditingController, decoration:  InputDecoration(labelText: trn('Question'))),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: q['kind'] as String,
                    decoration:  InputDecoration(labelText: trn('Answer')),
                    items: const [
                      DropdownMenuItem(value: 'text', child: Text('Short text')),
                      DropdownMenuItem(value: 'long_text', child: Text('Long text')),
                      DropdownMenuItem(value: 'yes_no', child: Text('Yes / no')),
                      DropdownMenuItem(value: 'choice', child: Text('Choice')),
                    ],
                    onChanged: (v) => setState(() => q['kind'] = v ?? 'text'),
                  ),
                ),
                Checkbox(value: q['required'] as bool, onChanged: (v) => setState(() => q['required'] = v ?? false)),
                const Text('Required'),
                IconButton(tooltip: trn('Remove'), onPressed: () => setState(() => _questions.remove(q)), icon: const Icon(Icons.remove_circle_outline)),
              ]),
              if (q['kind'] == 'choice')
                TextField(controller: q['options'] as TextEditingController, decoration:  InputDecoration(labelText: trn('Options (comma separated)'))),
            ]),
          ),
        const SizedBox(height: 20),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save')),
        if (!isNew) TextButton(onPressed: _archive, child: Text('Archive', style: TextStyle(color: theme.colorScheme.error))),
      ]),
    );
  }
}

/// One programme's cohorts (intakes).
class CohortsScreen extends ConsumerWidget {
  const CohortsScreen({super.key, required this.programmeId});
  final String programmeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final key = '/vendor/programmes/$programmeId';
    final data = ref.watch(moduleGetProvider(key));
    final canEdit = ref.watch(workspaceProvider).value?.can('programmes.cohorts') ?? false;
    void reload() => ref.invalidate(moduleGetProvider(key));
    Future<void> edit(Json c) async {
      final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => CohortFormScreen(cohort: c, programmeId: programmeId)));
      if (saved == true) reload();
    }

    return Scaffold(
      appBar: AppBar(title: Text(data.value == null ? 'Cohorts' : '${str(data.value!['title'])}: cohorts')),
      floatingActionButton: canEdit ? FloatingActionButton.extended(onPressed: () => edit(const {}), icon: const Icon(Icons.add), label: const Text('New cohort')) : null,
      body: data.when(
        loading: _loading,
        error: (e, _) => ErrorState(error: e, onRetry: reload),
        data: (p) {
          final cohorts = asJsonList(p['cohorts']);
          if (cohorts.isEmpty) {
            return const EmptyState(icon: Icons.calendar_month_outlined, title: 'No cohorts yet', message: 'A cohort is one intake: dates, capacity and its own applications.');
          }
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
            for (final c in cohorts) ...[
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(str(c['title']), style: theme.textTheme.titleMedium),
                        Text(
                          [
                            if (str(c['start_date']).isNotEmpty) 'Starts ${str(c['start_date'])}',
                            if (str(c['end_date']).isNotEmpty) 'ends ${str(c['end_date'])}',
                            str(c['location']),
                            str(c['instructor']),
                          ].where((s) => s.isNotEmpty).join(' · '),
                          style: theme.textTheme.bodySmall,
                        ),
                      ]),
                    ),
                    StatusChip(label: str(c['status_label'], _cap(str(c['status']))), tone: _cohortTone[str(c['status'])] ?? Tone.neutral, dense: true),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    StatusChip(
                      label: c['capacity'] != null ? '${intOf(c['enrolled_count'])}/${intOf(c['capacity'])} enrolled' : '${intOf(c['enrolled_count'])} enrolled · no limit',
                      dense: true,
                    ),
                    if (c['fee_rwf'] != null) StatusChip(label: formatRwf(intOf(c['fee_rwf'])), dense: true),
                    if (boolOf(c['accepting_applications'])) const StatusChip(label: 'Taking applications', tone: Tone.success, dense: true),
                  ]),
                  if (canEdit) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(onPressed: () => edit(c), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Edit')),
                  ],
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

class CohortFormScreen extends ConsumerStatefulWidget {
  const CohortFormScreen({super.key, required this.cohort, required this.programmeId});
  final Json cohort;
  final String programmeId;

  @override
  ConsumerState<CohortFormScreen> createState() => _CohortFormScreenState();
}

class _CohortFormScreenState extends ConsumerState<CohortFormScreen> {
  late final Json c = widget.cohort;
  late final bool isNew = str(c['id']).isEmpty;
  late final _c = {
    for (final k in ['title', 'description', 'instructor', 'location']) k: TextEditingController(text: str(c[k])),
    'capacity': TextEditingController(text: c['capacity'] == null ? '' : '${c['capacity']}'),
    'fee_rwf': TextEditingController(text: c['fee_rwf'] == null ? '' : '${c['fee_rwf']}'),
  };
  late String _status = str(c['status'], 'applications_open');
  late String _start = str(c['start_date']);
  late String _end = str(c['end_date']);
  late DateTime? _opens = dateOrNull(c['applications_open_at'])?.toLocal();
  late DateTime? _closes = dateOrNull(c['applications_close_at'])?.toLocal();
  bool _busy = false;

  Future<String?> _pickDay(String current) async {
    final initial = DateTime.tryParse(current) ?? DateTime.now();
    final d = await showDatePicker(context: context, initialDate: initial, firstDate: DateTime(2020), lastDate: DateTime(2100));
    return d == null ? null : _isoDay(d);
  }

  Future<DateTime?> _pickMoment(DateTime? current) async {
    final base = current ?? DateTime.now();
    final d = await showDatePicker(context: context, initialDate: base, firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (d == null || !mounted) return null;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    return DateTime(d.year, d.month, d.day, t?.hour ?? 0, t?.minute ?? 0);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final body = <String, dynamic>{
      for (final k in ['title', 'description', 'instructor', 'location']) k: _c[k]!.text.trim(),
      'status': _status,
      'capacity': numOrNull(_c['capacity']!.text),
      'fee_rwf': numOrNull(_c['fee_rwf']!.text),
      'start_date': _start.isEmpty ? null : _start,
      'end_date': _end.isEmpty ? null : _end,
      'applications_open_at': _opens?.toUtc().toIso8601String(),
      'applications_close_at': _closes?.toUtc().toIso8601String(),
    };
    final api = ref.read(apiClientProvider);
    final ok = await runAction(
      context,
      () => isNew ? api.post('/vendor/cohorts', data: {...body, 'programme_id': widget.programmeId}) : api.patch('/vendor/cohorts/${c['id']}', data: body),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok != null) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final yes = await confirm(context, title: 'Delete ${str(c['title'])}?', message: 'Only possible while nobody applied; otherwise cancel it.', confirmLabel: 'Delete', destructive: true);
    if (!yes || !mounted) return;
    final ok = await runAction(context, () => ref.read(apiClientProvider).delete('/vendor/cohorts/${c['id']}'));
    if (ok != null && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget field(String key, String label, {String? hint, String? helper, bool number = false, int lines = 1}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: _c[key],
            maxLines: lines,
            keyboardType: number ? TextInputType.number : null,
            decoration: InputDecoration(labelText: trn(label), hintText: trn(hint), helperText: trn(helper)),
          ),
        );
    Widget pick(String label, String value, VoidCallback onTap, VoidCallback onClear) => ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: Text(value.isEmpty ? 'Not set' : value),
          trailing: value.isEmpty ? const Icon(Icons.event_outlined) : IconButton(tooltip: trn('Clear'), onPressed: onClear, icon: const Icon(Icons.close)),
          onTap: onTap,
        );
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? 'New cohort' : 'Edit ${str(c['title'])}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        field('title', 'Name (optional)', hint: 'January 2027', helper: 'Empty: named after its start date.'),
        DropdownButtonFormField<String>(
          initialValue: _status,
          decoration:  InputDecoration(labelText: trn('Status')),
          items: [for (final (v, l) in _cohortStatuses) DropdownMenuItem(value: v, child: Text(l))],
          onChanged: (v) => setState(() => _status = v ?? 'applications_open'),
        ),
        const SizedBox(height: 4),
        pick('Starts (optional)', _start, () async {
          final d = await _pickDay(_start);
          if (d != null) setState(() => _start = d);
        }, () => setState(() => _start = '')),
        pick('Ends (optional)', _end, () async {
          final d = await _pickDay(_end);
          if (d != null) setState(() => _end = d);
        }, () => setState(() => _end = '')),
        pick('Applications open (optional)', _opens == null ? '' : formatDateTime(_opens), () async {
          final d = await _pickMoment(_opens);
          if (d != null) setState(() => _opens = d);
        }, () => setState(() => _opens = null)),
        pick('Applications close (optional)', _closes == null ? '' : formatDateTime(_closes), () async {
          final d = await _pickMoment(_closes);
          if (d != null) setState(() => _closes = d);
        }, () => setState(() => _closes = null)),
        const SizedBox(height: 8),
        field('capacity', 'Places (optional)', helper: 'Empty: no limit.', number: true),
        field('fee_rwf', 'Fee (RWF, optional)', helper: 'Empty: the programme price.', number: true),
        field('instructor', 'Instructor (optional)'),
        field('location', 'Location (optional)'),
        field('description', 'Description (optional)', lines: 2),
        if (!isNew) Text('Changing dates or the location, or cancelling, tells every participant.', style: theme.textTheme.bodySmall),
        const SizedBox(height: 16),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save')),
        if (!isNew) TextButton(onPressed: _delete, child: Text('Delete', style: TextStyle(color: theme.colorScheme.error))),
      ]),
    );
  }
}

// ---------------------------------------------------------------- applications

class _ApplicationsTab extends ConsumerStatefulWidget {
  const _ApplicationsTab();
  @override
  ConsumerState<_ApplicationsTab> createState() => _ApplicationsTabState();
}

class _ApplicationsTabState extends ConsumerState<_ApplicationsTab> {
  String _status = 'pending';
  String _search = '';
  String get _key => withQuery('/vendor/programme-applications', {'status': _status, 'search': _search, 'limit': 100});

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(moduleGetProvider(_key));
    void reload() => ref.invalidate(moduleGetProvider(_key));
    return RefreshIndicator(
      onRefresh: () async => reload(),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        DropdownButtonFormField<String>(
          initialValue: _status,
          items: [
            const DropdownMenuItem(value: '', child: Text('All')),
            for (final s in _appStatuses) DropdownMenuItem(value: s, child: Text(_cap(s))),
          ],
          onChanged: (v) => setState(() => _status = v ?? ''),
        ),
        const SizedBox(height: 8),
        TextField(
          decoration:  InputDecoration(prefixIcon: Icon(Icons.search), hintText: trn('Name, phone, email or reference')),
          onSubmitted: (v) => setState(() => _search = v.trim()),
        ),
        const SizedBox(height: 12),
        ...data.when(
          loading: () => [_loading()],
          error: (e, _) => [ErrorState(error: e, onRetry: reload)],
          data: (json) {
            final rows = asJsonList(json['applications']);
            if (rows.isEmpty) return [const SizedBox(height: 240, child: EmptyState(icon: Icons.fact_check_outlined, title: 'No applications here'))];
            return [
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (final a in rows)
                    ListTile(
                      title: Text(str(a['full_name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('${str(a['programme_title'])} · ${str(a['cohort_title'])}\n${formatDateTime(dateOrNull(a['created_at']))} · ${str(a['reference'])}'),
                      isThreeLine: true,
                      trailing: StatusChip(label: str(a['status_label']), tone: _appTone[str(a['status'])] ?? Tone.neutral, dense: true),
                      onTap: () async {
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ApplicationScreen(id: str(a['id']))));
                        reload();
                        ref.read(workspaceProvider.notifier).reload();
                      },
                    ),
                ]),
              ),
            ];
          },
        ),
      ]),
    );
  }
}

String _history(Json h) => [
      formatDateTime(dateOrNull(h['at'])),
      str(h['label']),
      str(h['by']),
      str(h['note']),
    ].where((s) => s.isNotEmpty).join(' · ');

Widget _feeBill(ThemeData theme, String label, int fee, int paid, [int refunded = 0]) {
  final due = (fee - paid).clamp(0, fee);
  return AppCard(
    child: Text(
      '$label ${formatRwf(fee)} · paid ${formatRwf(paid)}${refunded > 0 ? ' · refunded ${formatRwf(refunded)}' : ''}${due > 0 ? ' · ${formatRwf(due)} due (take it on the bill at the till)' : ''}',
      style: theme.textTheme.bodyMedium,
    ),
  );
}

class ApplicationScreen extends ConsumerStatefulWidget {
  const ApplicationScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<ApplicationScreen> createState() => _ApplicationScreenState();
}

class _ApplicationScreenState extends ConsumerState<ApplicationScreen> {
  final _note = TextEditingController();
  String? _busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final key = '/vendor/programme-applications/${widget.id}';
    final data = ref.watch(moduleGetProvider(key));
    final canDecide = ref.watch(workspaceProvider).value?.can('programmes.applications') ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(data.value == null ? 'Application' : str(data.value!['full_name']))),
      body: data.when(
        loading: _loading,
        error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(moduleGetProvider(key))),
        data: (a) {
          final next = asJsonList(a['allowed_next_statuses']);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            Wrap(spacing: 6, children: [
              StatusChip(label: str(a['status_label']), tone: _appTone[str(a['status'])] ?? Tone.neutral, dense: true),
              StatusChip(label: str(a['reference']), dense: true),
            ]),
            const SizedBox(height: 10),
            Text('${str(a['programme_title'])} · ${str(a['cohort_title'])}', style: theme.textTheme.titleMedium),
            Text([str(a['phone']), str(a['email']), str(a['location'])].where((s) => s.isNotEmpty).join(' · ')),
            if (str(a['notes']).isNotEmpty) ...[const SizedBox(height: 10), AppCard(child: Text(str(a['notes'])))],
            for (final x in asJsonList(a['answers'])) ...[
              const SizedBox(height: 10),
              Text(str(x['label']), style: theme.textTheme.bodySmall),
              Text(str(x['answer'], '—'), style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
            if (intOf(a['fee_rwf']) > 0) ...[const SizedBox(height: 10), _feeBill(theme, 'Application fee', intOf(a['fee_rwf']), intOf(a['amount_paid_rwf']))],
            if (canDecide && next.isNotEmpty) ...[
              const SizedBox(height: 14),
              TextField(controller: _note, decoration:  InputDecoration(labelText: trn('Note (optional; kept with the decision)'))),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in next)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: s['id'] == 'approved' ? const Color(0xFF047857) : s['id'] == 'rejected' ? theme.colorScheme.error : null,
                    ),
                    onPressed: _busy != null
                        ? null
                        : () async {
                            setState(() => _busy = str(s['id']));
                            await runAction(context, () => ref.read(apiClientProvider).post('$key/decision', data: {'status': s['id'], 'note': _note.text.trim()}));
                            if (!mounted) return;
                            setState(() => _busy = null);
                            ref.invalidate(moduleGetProvider(key));
                          },
                    child: Text(str(s['label'])),
                  ),
              ]),
              const SizedBox(height: 6),
              Text(
                'Approving takes a place in the cohort and makes them a participant. The applicant is told by SMS${str(a['email']).isNotEmpty ? ' or in the app' : ''}.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 14),
            for (final h in asJsonList(a['history'])) Text(_history(h), style: theme.textTheme.bodySmall),
          ]);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- participants

class _ParticipantsTab extends ConsumerStatefulWidget {
  const _ParticipantsTab();
  @override
  ConsumerState<_ParticipantsTab> createState() => _ParticipantsTabState();
}

class _ParticipantsTabState extends ConsumerState<_ParticipantsTab> {
  String _cohort = '';
  String _status = '';
  String _search = '';
  String get _key => withQuery('/vendor/participants', {'cohort_id': _cohort, 'status': _status, 'search': _search, 'limit': 200});

  @override
  Widget build(BuildContext context) {
    final cohorts = asJsonList(ref.watch(moduleGetProvider('/vendor/cohorts')).value?['cohorts']);
    final data = ref.watch(moduleGetProvider(_key));
    void reload() => ref.invalidate(moduleGetProvider(_key));
    return RefreshIndicator(
      onRefresh: () async => reload(),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        DropdownButtonFormField<String>(
          initialValue: _cohort,
          isExpanded: true,
          items: [
            const DropdownMenuItem(value: '', child: Text('Every cohort')),
            for (final c in cohorts) DropdownMenuItem(value: str(c['id']), child: Text('${str(c['programme_title'])}: ${str(c['title'])}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => _cohort = v ?? ''),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _status,
          items: [
            const DropdownMenuItem(value: '', child: Text('Any status')),
            for (final s in _partStatuses) DropdownMenuItem(value: s, child: Text(_cap(s))),
          ],
          onChanged: (v) => setState(() => _status = v ?? ''),
        ),
        const SizedBox(height: 8),
        TextField(decoration:  InputDecoration(prefixIcon: Icon(Icons.search), hintText: trn('Search')), onSubmitted: (v) => setState(() => _search = v.trim())),
        const SizedBox(height: 12),
        ...data.when(
          loading: () => [_loading()],
          error: (e, _) => [ErrorState(error: e, onRetry: reload)],
          data: (json) {
            final rows = asJsonList(json['participants']);
            if (rows.isEmpty) return [const SizedBox(height: 240, child: EmptyState(icon: Icons.groups_outlined, title: 'No participants yet', message: 'Approve applications to enrol people.'))];
            return [
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (final p in rows)
                    ListTile(
                      title: Text(str(p['full_name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${str(p['programme_title'])} · ${str(p['cohort_title'])}'),
                        Text(intOf(p['fee_rwf']) > 0 ? '${formatRwf(intOf(p['amount_paid_rwf']))} / ${formatRwf(intOf(p['fee_rwf']))}' : 'Free'),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(value: intOf(p['progress_percent']) / 100),
                      ]),
                      trailing: StatusChip(label: str(p['status_label']), tone: _partTone[str(p['status'])] ?? Tone.neutral, dense: true),
                      onTap: () async {
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ParticipantScreen(id: str(p['id']))));
                        reload();
                      },
                    ),
                ]),
              ),
            ];
          },
        ),
      ]),
    );
  }
}

class ParticipantScreen extends ConsumerStatefulWidget {
  const ParticipantScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<ParticipantScreen> createState() => _ParticipantScreenState();
}

class _ParticipantScreenState extends ConsumerState<ParticipantScreen> {
  double? _progress;
  bool _busy = false;

  String get _key => '/vendor/participants/${widget.id}';

  Future<void> _update(Map<String, dynamic> body) async {
    setState(() => _busy = true);
    await runAction(context, () => ref.read(apiClientProvider).patch(_key, data: body));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = null;
    });
    ref.invalidate(moduleGetProvider(_key));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = ref.watch(moduleGetProvider(_key));
    final canEdit = ref.watch(workspaceProvider).value?.can('programmes.participants') ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(data.value == null ? 'Participant' : str(data.value!['full_name']))),
      body: data.when(
        loading: _loading,
        error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(moduleGetProvider(_key))),
        data: (p) {
          final status = str(p['status']);
          final cert = p['certificate'] is Map ? asJson(p['certificate']) : null;
          final summary = asJson(p['attendance_summary']);
          final pct = _progress ?? intOf(p['progress_percent']).toDouble();
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              StatusChip(label: str(p['status_label']), tone: _partTone[status] ?? Tone.neutral, dense: true),
              StatusChip(label: '${str(p['programme_title'])} · ${str(p['cohort_title'])}', dense: true),
              if (cert != null) StatusChip(label: str(cert['number']), icon: Icons.workspace_premium_outlined, tone: Tone.warning, dense: true),
            ]),
            const SizedBox(height: 10),
            Text('${[str(p['phone']), str(p['email']), str(p['location'])].where((s) => s.isNotEmpty).join(' · ')} · enrolled ${formatDateTime(dateOrNull(p['enrolled_at']))}'),
            const SizedBox(height: 12),
            Row(children: [
              for (final k in ['present', 'late', 'absent', 'excused'])
                Expanded(
                  child: AppCard(
                    child: Column(children: [Text('${intOf(summary[k])}', style: theme.textTheme.titleLarge), Text(_cap(k), style: theme.textTheme.bodySmall)]),
                  ),
                ),
            ]),
            if (canEdit && status != 'withdrawn') ...[
              const SizedBox(height: 12),
              Text('Progress: ${pct.round()}%'),
              Slider(value: pct, max: 100, divisions: 20, onChanged: (v) => setState(() => _progress = v)),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (_progress != null) OutlinedButton(onPressed: _busy ? null : () => _update({'progress_percent': pct.round()}), child: const Text('Save progress')),
                if (status != 'completed') FilledButton(onPressed: _busy ? null : () => _update({'status': 'completed'}), child: const Text('Mark completed')),
                if (status == 'completed' && cert == null)
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () async {
                            final title = await askText(context, title: 'Certificate title (optional)', initial: str(p['programme_title']), okLabel: 'Issue');
                            if (title == null) return;
                            await _update({'issue_certificate': true, 'certificate_title': title});
                          },
                    icon: const Icon(Icons.workspace_premium_outlined),
                    label: const Text('Issue certificate'),
                  ),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          final note = await askText(context, title: 'Why are they leaving? Their place is freed.', okLabel: 'Withdraw');
                          if (note == null || note.isEmpty) return;
                          await _update({'status': 'withdrawn', 'note': note});
                        },
                  child: Text('Withdraw', style: TextStyle(color: theme.colorScheme.error)),
                ),
              ]),
            ],
            const SizedBox(height: 12),
            if (intOf(p['fee_rwf']) > 0)
              _feeBill(theme, 'Programme fee', intOf(p['fee_rwf']), intOf(p['amount_paid_rwf']), intOf(p['refunded_rwf']))
            else
              Text('No fee for this participant.', style: theme.textTheme.bodySmall),
            if (asJsonList(p['attendance']).isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Attendance', style: theme.textTheme.titleSmall),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final r in asJsonList(p['attendance']))
                  StatusChip(
                    label: '${str(r['date'])} ${str(r['status'])}${asJsonList(r['edits']).isNotEmpty ? ' (edited)' : ''}',
                    tone: switch (str(r['status'])) { 'present' => Tone.success, 'late' => Tone.warning, 'absent' => Tone.danger, _ => Tone.neutral },
                    dense: true,
                  ),
              ]),
            ],
            if (asJsonList(p['other_enrolments']).isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Also: ${asJsonList(p['other_enrolments']).map((o) => '${str(o['cohort_title'])} (${str(o['status_label'])})').join(', ')}', style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 12),
            for (final h in asJsonList(p['history'])) Text(_history(h), style: theme.textTheme.bodySmall),
          ]);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- attendance

class _AttendanceTab extends ConsumerStatefulWidget {
  const _AttendanceTab();
  @override
  ConsumerState<_AttendanceTab> createState() => _AttendanceTabState();
}

class _AttendanceTabState extends ConsumerState<_AttendanceTab> {
  String _cohort = '';
  String _date = _isoDay(DateTime.now());
  final Map<String, String> _marks = {};
  final _reason = TextEditingController();
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canMark = ref.watch(workspaceProvider).value?.can('programmes.attendance') ?? false;
    final live = asJsonList(ref.watch(moduleGetProvider('/vendor/cohorts')).value?['cohorts'])
        .where((c) => c['status'] != 'draft' && c['status'] != 'cancelled')
        .toList();
    final chosen = _cohort.isNotEmpty ? _cohort : (live.isEmpty ? '' : str(live.first['id']));
    final key = withQuery('/vendor/cohorts/$chosen/attendance', {'date': _date});
    final data = chosen.isEmpty ? null : ref.watch(moduleGetProvider(key));
    final rows = asJsonList(data?.value?['rows']);
    final editingRecorded = rows.any((r) => _marks[str(r['participant_id'])] != null && r['status'] != null && _marks[str(r['participant_id'])] != r['status']);

    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
      DropdownButtonFormField<String>(
        initialValue: chosen.isEmpty ? null : chosen,
        isExpanded: true,
        hint: const Text('No cohorts yet'),
        items: [for (final c in live) DropdownMenuItem(value: str(c['id']), child: Text('${str(c['programme_title'])}: ${str(c['title'])}', overflow: TextOverflow.ellipsis))],
        onChanged: (v) => setState(() {
          _cohort = v ?? '';
          _marks.clear();
        }),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Day'),
        subtitle: Text(_date),
        trailing: const Icon(Icons.event_outlined),
        onTap: () async {
          final d = await showDatePicker(context: context, initialDate: DateTime.parse(_date), firstDate: DateTime(2020), lastDate: DateTime.now());
          if (d != null) {
            setState(() {
              _date = _isoDay(d);
              _marks.clear();
            });
          }
        },
      ),
      if (data != null)
        ...data.when(
          loading: () => [_loading()],
          error: (e, _) => [ErrorState(error: e, onRetry: () => ref.invalidate(moduleGetProvider(key)))],
          data: (_) => rows.isEmpty
              ? [const SizedBox(height: 200, child: EmptyState(icon: Icons.groups_outlined, title: 'Nobody enrolled in this cohort yet'))]
              : [
                  for (final r in rows)
                    AppCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${str(r['full_name'])}${boolOf(r['edited']) ? ' · edited' : ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, children: [
                          for (final s in ['present', 'late', 'absent', 'excused'])
                            ChoiceChip(
                              label: Text(_cap(s)),
                              selected: (_marks[str(r['participant_id'])] ?? r['status']) == s,
                              onSelected: canMark ? (_) => setState(() => _marks[str(r['participant_id'])] = s) : null,
                            ),
                        ]),
                      ]),
                    ),
                ],
        ),
      if (_marks.isNotEmpty && canMark) ...[
        const SizedBox(height: 12),
        if (editingRecorded) TextField(controller: _reason, decoration:  InputDecoration(labelText: trn('Why are you changing a recorded mark?'))),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  await runAction(
                    context,
                    () => ref.read(apiClientProvider).post('/vendor/cohorts/$chosen/attendance', data: {
                      'date': _date,
                      'reason': _reason.text.trim(),
                      'entries': [for (final e in _marks.entries) {'participant_id': e.key, 'status': e.value}],
                    }),
                  );
                  if (!mounted) return;
                  setState(() {
                    _busy = false;
                    _marks.clear();
                    _reason.clear();
                  });
                  ref.invalidate(moduleGetProvider(key));
                },
          child: const Text('Save attendance'),
        ),
        Text(' ', style: theme.textTheme.bodySmall),
      ],
    ]);
  }
}
