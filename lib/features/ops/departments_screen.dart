import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/media_url.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'floor_screens.dart' show selectField;
import 'ops_kit.dart';

/// Kinds of team a dish can go to, with words in dish names that suggest them
/// (the website's `departmentKinds.js`).
const departmentKinds = <(String, String, List<String>)>[
  ('restaurant', 'Kitchen', []),
  ('bakery', 'Bakery', ['cake', 'bread', 'croissant', 'muffin', 'pastry', 'cookie', 'donut', 'doughnut', 'mandazi', 'samosa', 'pie', 'bun']),
  ('coffee', 'Coffee', ['coffee', 'tea', 'latte', 'cappuccino', 'espresso', 'americano', 'macchiato', 'mocha', 'chai', 'icyayi']),
  ('bar', 'Bar', ['beer', 'wine', 'cocktail', 'whisky', 'whiskey', 'vodka', 'gin', 'rum', 'primus', 'mutzig', 'skol']),
  ('juice_bar', 'Juice bar', ['juice', 'smoothie', 'milkshake', 'shake']),
  ('desserts', 'Desserts', ['ice cream', 'dessert', 'sundae', 'pudding']),
];

/// The kind a dish name suggests among [allowed] (Kitchen when nothing matches).
String guessKind(String name, List<String> allowed) {
  final text = name.toLowerCase();
  for (final k in departmentKinds) {
    if (allowed.contains(k.$1) && k.$3.any(text.contains)) return k.$1;
  }
  return allowed.contains('restaurant') ? 'restaurant' : allowed.first;
}

/// Departments inside this kitchen (the website's VendorDepartmentsPage):
/// Food, Coffee, Bakery, Bar… each with its own dishes, staff, stages and
/// queue. Optional: with none, the kitchen works as one.
class DepartmentsScreen extends ConsumerStatefulWidget {
  const DepartmentsScreen({super.key});

  @override
  ConsumerState<DepartmentsScreen> createState() => _DepartmentsScreenState();
}

class _DepartmentsScreenState extends ConsumerState<DepartmentsScreen> with OpsPage {
  @override
  Future<Object?> fetch() => api.get('/vendor/departments');

  Future<void> _edit(Json? department) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _DepartmentForm(department: department, categories: asJsonList(data?['categories'])),
    ));
    if (saved == true) {
      await load(silent: true);
      ref.invalidate(workspaceProvider);
      if (mounted) showSuccess(context, department == null ? 'Department created.' : 'Saved.');
    }
  }

  Future<void> _sort(List<Json> departments) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _SortDishes(departments: departments)));
    if (saved == true) {
      await load(silent: true);
      ref.invalidate(workspaceProvider);
      if (mounted) showSuccess(context, 'Saved.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSort = ws.canIn('departments.create') && (ws.canIn('menu.assign_departments') || ws.canIn('menu.edit'));
    return Scaffold(
      appBar: AppBar(title: const Text('Departments')),
      floatingActionButton: ws.canIn('departments.create')
          ? FloatingActionButton.extended(onPressed: () => _edit(null), icon: const Icon(Icons.add), label: const Text('Create department'))
          : null,
      body: body((json) {
        final departments = asJsonList(json['departments']);
        final unassigned = intOf(json['unassigned_products']);
        return [
          if (canSort && (departments.isEmpty || unassigned > 0))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AppCard(
                onTap: () => _sort(departments),
                color: toneColors(context, Tone.brand).background,
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(departments.isEmpty ? 'Send each dish to the right team' : '$unassigned ${unassigned == 1 ? 'dish' : 'dishes'} in no department',
                          style: const TextStyle(fontWeight: FontWeight.w900)),
                      const Text('Pilau to the kitchen, cake to the baker, coffee to the barista. One bill for the customer.', style: TextStyle(fontSize: 12)),
                    ]),
                  ),
                  const Icon(Icons.auto_fix_high_rounded),
                ]),
              ),
            ),
          if (departments.isEmpty)
            const EmptyState(
              icon: Icons.layers_outlined,
              title: 'No departments yet',
              message: 'Your kitchen works as one until you add some. Add departments such as Food, Coffee or Bakery to give each its own menu, staff and preparation queue.',
            ),
          for (final d in departments)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Opacity(opacity: boolOf(d['is_active'], true) ? 1 : 0.7, child: _card(d)),
            ),
          const SizedBox(height: 70),
        ];
      }),
    );
  }

  Widget _card(Json d) {
    final image = strOrNull(d['image_url']);
    final stages = asJsonList(asJson(d['workflow'])['stages']).map((s) => str(s['label'])).join(' → ');
    Widget mini(IconData icon, String label, Object? value) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(color: toneColors(context, Tone.neutral).background, borderRadius: BorderRadius.circular(12)),
            child: Column(children: [
              Icon(icon, size: 16),
              Text('${intOf(value)}', style: const TextStyle(fontWeight: FontWeight.w900)),
              Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
            ]),
          ),
        );
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: 46,
              height: 46,
              color: toneColors(context, Tone.brand).background,
              alignment: Alignment.center,
              child: image != null
                  ? Image.network(resolveMediaUrl(image) ?? image, fit: BoxFit.cover, width: 46, height: 46, errorBuilder: (_, _, _) => Text(str(d['code_prefix'])))
                  : Text(str(d['code_prefix']), style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(str(d['name']), style: const TextStyle(fontWeight: FontWeight.w900)),
              Text(str(d['category_label']), style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
          boolOf(d['is_active'], true) ? const StatusChip(label: 'Active', tone: Tone.success, dense: true) : const StatusChip(label: 'Off', tone: Tone.danger, dense: true),
        ]),
        if (strOrNull(d['description']) != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(str(d['description']), style: Theme.of(context).textTheme.bodySmall)),
        const SizedBox(height: 10),
        Row(children: [
          mini(Icons.restaurant_menu, tr('Products'), d['product_count']),
          mini(Icons.people_outline, tr('Staff'), d['staff_count']),
          mini(Icons.soup_kitchen_outlined, tr('Open tickets'), d['open_tickets']),
        ]),
        if (stages.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${tr('Stages')}: $stages', style: Theme.of(context).textTheme.bodySmall)),
        const SizedBox(height: 8),
        Row(children: [
          if (allowed('PATCH /vendor/departments/:department_id', str(d['id'])))
            Expanded(child: OutlinedButton.icon(onPressed: () => _edit(d), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Manage'))),
          if (ws.canIn('departments.delete')) ...[
            const SizedBox(width: 8),
            IconButton.outlined(
              tooltip: trn('Delete ${str(d['name'])}'),
              color: toneColors(context, Tone.danger).foreground,
              onPressed: busy.isNotEmpty
                  ? null
                  : () async {
                      final yes = await confirm(context, title: 'Delete ${str(d['name'])}?', message: 'Its dishes stay on your menu without a department.', confirmLabel: 'Delete', destructive: true);
                      if (yes) {
                        await run(str(d['id']), () => api.delete('/vendor/departments/${Uri.encodeComponent(str(d['id']))}'), success: 'Department deleted.');
                        ref.invalidate(workspaceProvider);
                      }
                    },
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ]),
      ]),
    );
  }
}

class _DepartmentForm extends ConsumerStatefulWidget {
  const _DepartmentForm({required this.department, required this.categories});
  final Json? department;
  final List<Json> categories;

  @override
  ConsumerState<_DepartmentForm> createState() => _DepartmentFormState();
}

class _DepartmentFormState extends ConsumerState<_DepartmentForm> {
  Json get d => widget.department ?? const {};
  Json get workflow => asJson(d['workflow']);
  late final name = TextEditingController(text: str(d['name']));
  late final customCategory = TextEditingController(text: str(d['custom_category']));
  late final description = TextEditingController(text: str(d['description']));
  late final codePrefix = TextEditingController(text: str(d['code_prefix']));
  late final stations = TextEditingController(text: asJsonList(d['stations']).map((s) => str(s['name'])).join(', '));
  late String category = strOrNull(d['category']) ?? 'restaurant';
  late bool active = boolOf(d['is_active'], true);
  late bool useAccept = boolOf(workflow['use_accept'], true);
  late bool usePreparing = boolOf(workflow['use_preparing'], true);
  late final labels = {
    for (final stage in const ['pending', 'accepted', 'preparing', 'ready'])
      stage: TextEditingController(text: strOrNull(asJson(workflow['labels'])[stage]) ?? '${stage[0].toUpperCase()}${stage.substring(1)}'),
  };
  late final managers = stringList(d['manager_staff_ids']).toSet();
  Set<String>? members;
  List<Json> staff = const [];
  bool busy = false;
  bool more = false;

  bool get isNew => widget.department == null;
  KitchenWorkspace get ws => ref.read(workspaceProvider).value ?? const KitchenWorkspace();

  @override
  void initState() {
    super.initState();
    final api = ref.read(apiClientProvider);
    if (ws.canIn('staff.view')) {
      api.get('/vendor/staff').then((r) {
        if (mounted) setState(() => staff = asJsonList(asJson(r)['staff']));
      }).catchError((_) {});
    }
    if (!isNew) {
      api.get('/vendor/departments/${Uri.encodeComponent(str(d['id']))}').then((r) {
        if (mounted && members == null) setState(() => members = asJsonList(asJson(r)['staff']).map((s) => str(s['id'])).toSet());
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    for (final c in [name, customCategory, description, codePrefix, stations, ...labels.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => busy = true);
    final api = ref.read(apiClientProvider);
    final old = asJsonList(d['stations']);
    final body = <String, dynamic>{
      'name': name.text.trim(),
      'category': category,
      'custom_category': customCategory.text.trim(),
      'description': description.text.trim(),
      'is_active': active,
      'workflow': {
        'use_accept': useAccept,
        'use_preparing': usePreparing,
        'labels': {for (final e in labels.entries) e.key: e.value.text.trim()},
      },
      'stations': [
        for (final n in stations.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty))
          {'name': n, if (old.any((s) => s['name'] == n)) 'id': old.firstWhere((s) => s['name'] == n)['id']},
      ],
      if (codePrefix.text.trim().isNotEmpty) 'code_prefix': codePrefix.text.trim(),
      if (ws.canIn('staff.view') && ws.canIn('staff.assign_roles')) 'manager_staff_ids': managers.toList(),
    };
    try {
      final saved = asJson(isNew ? await api.post('/vendor/departments', data: body) : await api.patch('/vendor/departments/${Uri.encodeComponent(str(d['id']))}', data: body));
      final savedId = str(saved['id'] ?? asJson(saved['department'])['id']);
      if (!isNew && members != null && ws.canIn('departments.manage_staff', savedId)) {
        await api.put('/vendor/departments/${Uri.encodeComponent(savedId)}/staff', data: {'staff_ids': members!.toList()});
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _people(String title, Set<String> picked, {String? hint}) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final s in staff)
              FilterChip(
                label: Text(str(s['name'])),
                selected: picked.contains(str(s['id'])),
                onSelected: (on) => setState(() => on ? picked.add(str(s['id'])) : picked.remove(str(s['id']))),
              ),
          ]),
          if (hint != null) Text(hint, style: Theme.of(context).textTheme.bodySmall),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? 'Create department' : 'Manage ${str(d['name'])}')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: name, autofocus: isNew, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Name'), hintText: trn('Coffee Bar'))),
        const SizedBox(height: 10),
        if (widget.categories.isNotEmpty)
          selectField<String>('Category', widget.categories.any((c) => c['id'] == category) ? category : null, {for (final c in widget.categories) str(c['id']): str(c['label'])}, (v) => setState(() => category = v ?? category)),
        if (category == 'custom') ...[
          const SizedBox(height: 10),
          TextField(controller: customCategory, decoration: InputDecoration(labelText: trn('Your category name'), hintText: trn('Ice cream'))),
        ],
        SwitchListTile(contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => setState(() => active = v), title: const Text('Active (its dishes show on the menu)')),
        TextButton(onPressed: () => setState(() => more = !more), child: Text(more ? 'Fewer details' : 'More details (optional)')),
        if (more) ...[
          TextField(controller: codePrefix, maxLength: 3, decoration: InputDecoration(labelText: trn('Ticket letters'), hintText: trn('Auto'))),
          TextField(controller: description, minLines: 1, maxLines: 3, decoration: InputDecoration(labelText: trn('Description'))),
          const SizedBox(height: 12),
          const Text('Preparation stages', style: TextStyle(fontWeight: FontWeight.w900)),
          CheckboxListTile(contentPadding: EdgeInsets.zero, value: useAccept, onChanged: (v) => setState(() => useAccept = v ?? true), title: const Text('Staff accept tickets first')),
          CheckboxListTile(contentPadding: EdgeInsets.zero, value: usePreparing, onChanged: (v) => setState(() => usePreparing = v ?? true), title: const Text('Use a "preparing" stage')),
          for (final e in labels.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(controller: e.value, decoration: InputDecoration(labelText: '${tr('Name for')} "${e.key}"')),
            ),
          TextField(controller: stations, decoration: InputDecoration(labelText: trn('Stations (comma separated, optional)'), hintText: trn('Grill, Fryer, Espresso bar'))),
        ],
        if (ws.canIn('staff.view') && staff.isNotEmpty) ...[
          if (!isNew && members != null) _people('Employees in this department', members!),
          if (ws.canIn('staff.assign_roles')) _people('Managers', managers, hint: tr("Managers run this department's queue, menu, stock and reports, nothing else.")),
        ],
        const SizedBox(height: 16),
        FilledButton(onPressed: busy || name.text.trim().isEmpty ? null : _save, child: Text(isNew ? 'Create department' : 'Save changes')),
      ]),
    );
  }
}

/// "Who makes what": choose the teams, then which one makes each dish (a guess from the name to start).
class _SortDishes extends ConsumerStatefulWidget {
  const _SortDishes({required this.departments});
  final List<Json> departments;

  @override
  ConsumerState<_SortDishes> createState() => _SortDishesState();
}

class _SortDishesState extends ConsumerState<_SortDishes> {
  List<Json>? dishes;
  Object? error;
  late List<String> kinds = () {
    final existing = widget.departments.map((d) => str(d['category'])).where((c) => departmentKinds.any((k) => k.$1 == c)).toSet().toList();
    return existing.isEmpty ? ['restaurant'] : existing;
  }();
  final picked = <String, String>{};
  bool busy = false;

  @override
  void initState() {
    super.initState();
    ref.read(apiClientProvider).get('/vendor/menu', query: {'limit': 100}).then((r) {
      if (mounted) setState(() => dishes = asJsonList(asJson(r)['items']));
    }).catchError((Object e) {
      if (mounted) setState(() => error = e);
    });
  }

  String _categoryOf(Json dish) {
    final p = picked[str(dish['id'])];
    if (p != null && kinds.contains(p)) return p;
    final current = widget.departments.where((d) => d['id'] == dish['department_id']).map((d) => str(d['category'])).firstOrNull;
    return current != null && kinds.contains(current) ? current : guessKind(str(dish['name']), kinds);
  }

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      await ref.read(apiClientProvider).post('/vendor/departments/setup', data: {
        'departments': kinds,
        'dishes': [for (final d in dishes!) {'menu_item_id': d['id'], 'category': _categoryOf(d)}],
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = {for (final k in departmentKinds) if (kinds.contains(k.$1)) k.$1: k.$2};
    return Scaffold(
      appBar: AppBar(title: const Text('Who makes what')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(tr('Your teams').toUpperCase(), style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final k in departmentKinds)
            FilterChip(
              label: Text(k.$2),
              selected: kinds.contains(k.$1),
              onSelected: (on) => setState(() {
                if (on) {
                  kinds = [...kinds, k.$1];
                } else if (kinds.length > 1) {
                  kinds = kinds.where((x) => x != k.$1).toList();
                }
              }),
            ),
        ]),
        const SizedBox(height: 12),
        if (error != null) ErrorState(error: error!),
        if (dishes == null && error == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
        if (dishes != null && dishes!.isEmpty) const Text('Add dishes to your menu first.'),
        for (final dish in dishes ?? const <Json>[])
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Expanded(child: Text(str(dish['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
              const SizedBox(width: 8),
              SizedBox(width: 150, child: selectField<String>('Team', _categoryOf(dish), options, (v) => setState(() => picked[str(dish['id'])] = v ?? _categoryOf(dish)))),
            ]),
          ),
        const SizedBox(height: 12),
        FilledButton(onPressed: busy || (dishes ?? const []).isEmpty ? null : _save, child: const Text('Save')),
      ]),
    );
  }
}

const _areas = {
  '': 'Everything',
  'ticket': 'Preparation',
  'service': 'Service',
  'invoice': 'Payments',
  'staff': 'Staff',
  'role': 'Roles',
  'inventory': 'Stock',
  'table': 'Tables',
  'department': 'Departments',
  'order': 'Orders',
  'customer': 'Customers',
  'reservation': 'Reservations',
  'promotion': 'Promotions',
  'expense': 'Expenses',
  'cashier': 'Tills',
  'security': 'Sign-ins & security',
};

/// Who did what in the kitchen, newest first, never edited (the website's VendorActivityPage).
class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});

  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> with OpsPage {
  String area = '';
  int limit = 50;

  @override
  Duration? get every => const Duration(seconds: 20);

  @override
  Future<Object?> fetch() => api.get('/vendor/activity', query: {if (area.isNotEmpty) 'action': area, 'limit': limit});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Activity log')),
      body: body(header: [
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final e in _areas.entries)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(e.value),
                  selected: area == e.key,
                  onSelected: (_) => setState(() {
                    area = e.key;
                    data = null;
                    load();
                  }),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
      ], (json) {
        final items = asJsonList(json['items']);
        if (items.isEmpty) return [const EmptyState(icon: Icons.history, title: 'Nothing recorded yet')];
        final total = intOf(asJson(json['meta'])['total']);
        return [
          for (final e in items)
            Builder(builder: (context) {
              final actor = asJson(e['actor']);
              final type = str(actor['type']);
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: AppCard(
                  padding: const EdgeInsets.all(10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    StatusChip(label: strOrNull(actor['name']) ?? type, tone: type == 'staff' ? Tone.info : type == 'owner' ? Tone.brand : Tone.neutral, dense: true),
                    const SizedBox(width: 8),
                    Expanded(child: Text(strOrNull(e['summary']) ?? str(e['action']), style: const TextStyle(fontSize: 13))),
                    const SizedBox(width: 6),
                    Text(whenLabel(e['created_at']), style: Theme.of(context).textTheme.labelSmall),
                  ]),
                ),
              );
            }),
          if (total > items.length && limit < 100)
            OutlinedButton(
              onPressed: () {
                setState(() => limit = (limit + 50).clamp(0, 100));
                load();
              },
              child: const Text('Show more'),
            ),
        ];
      }),
    );
  }
}
