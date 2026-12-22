import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../state/admin_session.dart';
import '../../ui/format.dart';
import '../../ui/query.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// MARKETPLACE catalogue (the website's AdminMarketplaceCatalogPage): the
/// global categories every shop product sits in (any depth), the reusable
/// attributes, each category's fields (its template, inherited by its
/// subcategories) and shops' requests for new categories. Food categories
/// are separate (Categories).
class MarketCatalogPage extends StatefulWidget {
  const MarketCatalogPage({super.key, this.initialTab});
  final String? initialTab;

  @override
  State<MarketCatalogPage> createState() => _MarketCatalogPageState();
}

const _tabs = [('categories', 'Categories'), ('attributes', 'Attributes'), ('requests', 'Requests')];

/// "Electronics & Technology › Phones and Accessories", for every category in the tree.
List<({String id, String label})> _flatten(List<Json> nodes, [List<String> trail = const []]) => [
      for (final n in nodes) ...[
        (id: jstr(n['id']), label: [...trail, jstr(n['name'])].join(' › ')),
        ..._flatten(jlist(n['children']), [...trail, jstr(n['name'])]),
      ],
    ];

class _MarketCatalogPageState extends State<MarketCatalogPage> {
  late String tab = _tabs.any((t) => t.$1 == widget.initialTab) ? widget.initialTab! : 'categories';

  @override
  Widget build(BuildContext context) => PageBody(children: [
        const PageHeader(
          title: 'Marketplace catalogue',
          description: "Categories, their fields and filters, and shops' requests. Shops pick these for their products; customers browse and filter with them.",
        ),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (id, label) in _tabs) SmallButton(label, primary: tab == id, onPressed: () => setState(() => tab = id)),
        ]),
        switch (tab) {
          'attributes' => const _AttributesTab(),
          'requests' => const _RequestsTab(),
          _ => const _CategoriesTab(),
        },
      ]);
}

/* ------------------------------- categories ------------------------------- */

class _CategoriesTab extends StatefulWidget {
  const _CategoriesTab();

  @override
  State<_CategoriesTab> createState() => _CategoriesTabState();
}

class _CategoriesTabState extends State<_CategoriesTab> {
  late final session = context.read<AdminSession>();
  late final query = Query<Json>(() async => jmap(await session.api.marketCategories()), client: session.client);
  final Set<String> open = {};
  Object? error;

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  List<Json> get roots => jlist(query.data?['categories']);

  Future<void> _act(Future<void> Function() action) async {
    setState(() => error = null);
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  Future<void> _move(List<Json> siblings, int index, int by, String parentId) => _act(() async {
        final ids = [for (final c in siblings) jstr(c['id'])];
        final moved = ids.removeAt(index);
        ids.insert(index + by, moved);
        await session.api.reorderMarketCategories({'parent_id': parentId, 'ids': ids});
      });

  Future<void> _edit({Json? category, String? parentId}) async {
    final saved = await showAppSheet<bool>(context, _CategorySheet(category: category, parentId: parentId, all: _flatten(roots)));
    if (saved == true && mounted) showToast(context, 'Category saved.');
  }

  List<Widget> _rows(List<Json> nodes, String parentId, bool canWrite) {
    final p = Palette.of(context);
    return [
      for (final (i, c) in nodes.indexed) ...[
        Container(
          padding: EdgeInsets.only(left: jint(c['depth']) * 16.0, top: 6, bottom: 6),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              SizedBox(
                width: 28,
                child: jlist(c['children']).isEmpty
                    ? null
                    : IconButton(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        tooltip: trn(open.contains(jstr(c['id'])) ? 'Close' : 'Open'),
                        onPressed: () => setState(() => open.contains(jstr(c['id'])) ? open.remove(jstr(c['id'])) : open.add(jstr(c['id']))),
                        icon: Icon(open.contains(jstr(c['id'])) ? Icons.expand_more : Icons.chevron_right, size: 18),
                      ),
              ),
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(jstr(c['name']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.text)),
                  Text(
                    '${jlist(c['children']).isEmpty ? '' : '${jlist(c['children']).length} sub · '}${jint(c['product_count'])} products',
                    style: TextStyle(fontSize: 11, color: p.faint),
                  ),
                  if (jstr(c['status']) != 'active') const ToneBadge('Off'),
                ]),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.only(left: 28, top: 4),
              child: Wrap(spacing: 4, runSpacing: 4, children: [
                if (canWrite) ...[
                  SmallButton('↑', ghost: true, onPressed: i == 0 ? null : () => _move(nodes, i, -1, parentId)),
                  SmallButton('↓', ghost: true, onPressed: i == nodes.length - 1 ? null : () => _move(nodes, i, 1, parentId)),
                ],
                SmallButton('Fields', icon: Icons.tune, onPressed: () => showAppSheet<void>(context, _TemplateSheet(category: c))),
                if (canWrite) ...[
                  SmallButton('Sub', icon: Icons.add, onPressed: () => _edit(parentId: jstr(c['id']))),
                  SmallButton('Edit', onPressed: () => _edit(category: c)),
                  SmallButton(
                    jstr(c['status']) == 'active' ? 'Switch off' : 'Switch on',
                    ghost: true,
                    onPressed: () => _act(() => session.api.updateMarketCategory(jstr(c['id']), {'status': jstr(c['status']) == 'active' ? 'inactive' : 'active'})),
                  ),
                ],
              ]),
            ),
          ]),
        ),
        if (open.contains(jstr(c['id']))) ..._rows(jlist(c['children']), jstr(c['id']), canWrite),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final canWrite = session.can('categories:write');
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Categories', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Palette.of(context).text))),
          if (canWrite) WebButton(label: 'New category', icon: Icons.add, onPressed: () => _edit(parentId: '')),
        ]),
        const SizedBox(height: 4),
        const Hint('Switched-off categories (and everything under them) are hidden from customers and from new products. Products already in them keep working.'),
        if (error != null) ErrorNote(error: error),
        QueryView<Json>(
          query: query,
          builder: (context, _) => roots.isEmpty
              ? const EmptyState(icon: Icons.account_tree_outlined, title: 'No categories yet')
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _rows(roots, '', canWrite)),
        ),
      ]),
    );
  }
}

class _CategorySheet extends StatefulWidget {
  const _CategorySheet({this.category, this.parentId, required this.all});
  final Json? category;
  final String? parentId;
  final List<({String id, String label})> all;

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> with BusyState {
  Json? get c => widget.category;
  late final name = TextEditingController(text: jstr(c?['name']));
  late final description = TextEditingController(text: jstr(c?['description']));
  late final slug = TextEditingController(text: jstr(c?['slug']));
  late final icon = TextEditingController(text: jstr(c?['icon']));
  late final seoTitle = TextEditingController(text: jstr(jmap(c?['seo'])['title']));
  late final seoDescription = TextEditingController(text: jstr(jmap(c?['seo'])['description']));
  late String parent = c != null ? jstr(c!['parent_id']) : widget.parentId ?? '';
  bool removePicture = false;

  @override
  void dispose() {
    for (final t in [name, description, slug, icon, seoTitle, seoDescription]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    final api = context.read<AdminSession>().api;
    final body = <String, dynamic>{
      'name': name.text.trim(),
      'parent_id': parent.isEmpty ? null : parent,
      'description': description.text.trim(),
      'icon': icon.text.trim(),
      'seo': {'title': seoTitle.text.trim(), 'description': seoDescription.text.trim()},
      if (c != null && slug.text.trim() != jstr(c!['slug'])) 'slug': slug.text.trim(),
      if (removePicture) 'image_url': '',
    };
    final ok = await run(() => c != null ? api.updateMarketCategory(jstr(c!['id']), body) : api.createMarketCategory(body));
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    // A category cannot go inside itself or its own subcategories.
    final own = c == null ? null : widget.all.where((x) => x.id == jstr(c!['id'])).firstOrNull?.label;
    final parents = widget.all.where((x) => c == null || (x.id != jstr(c!['id']) && !(own != null && x.label.startsWith('$own ›')))).toList();
    return SheetScaffold(
      title: c == null ? 'New category' : 'Edit ${jstr(c!['name'])}',
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        BusyButton(label: 'Save', busy: busy, onPressed: name.text.trim().length < 2 ? null : submit),
      ],
      children: [
        TextField(controller: name, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Name'), hintText: trn('e.g. Solar & Energy'))),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: parents.any((x) => x.id == parent) ? parent : '',
          decoration: InputDecoration(labelText: trn('Inside')),
          items: [
            const DropdownMenuItem(value: '', child: Text('At the top')),
            for (final x in parents) DropdownMenuItem(value: x.id, child: Text(x.label, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => parent = v ?? ''),
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('More details (optional)'),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: spaced([
            TextField(controller: description, minLines: 2, maxLines: 4, decoration: InputDecoration(labelText: trn('Description'))),
            if (c != null) TextField(controller: slug, decoration: InputDecoration(labelText: trn('Web address name'), helperText: trn('Used in links: /marketplace?category=…'))),
            TextField(controller: icon, decoration: InputDecoration(labelText: trn('Icon name'), hintText: trn('e.g. smartphone'))),
            TextField(controller: seoTitle, decoration: InputDecoration(labelText: trn('Search engine title'))),
            TextField(controller: seoDescription, minLines: 2, maxLines: 3, decoration: InputDecoration(labelText: trn('Search engine description'))),
            if (jstr(c?['image_url']).isNotEmpty)
              CheckboxListTile(contentPadding: EdgeInsets.zero, value: removePicture, onChanged: (v) => setState(() => removePicture = v == true), title: const Text('Remove the picture')),
          ]),
        ),
        if (actionError != null) ErrorNote(error: actionError),
      ],
    );
  }
}

const _roleLabel = {'spec': 'Specification', 'variation': 'Buying option', 'customization': 'Customer types in'};

/// A category's fields: what it adds, and what it changes or switches off from
/// its parents. Saving bumps the template version; products keep their values.
class _TemplateSheet extends StatefulWidget {
  const _TemplateSheet({required this.category});
  final Json category;

  @override
  State<_TemplateSheet> createState() => _TemplateSheetState();
}

class _TemplateSheetState extends State<_TemplateSheet> with BusyState {
  late final session = context.read<AdminSession>();
  List<Json>? rows;
  List<Json> attributes = const [];
  int version = 0;
  bool changed = false;
  String adding = '';
  Object? loadError;

  String get id => jstr(widget.category['id']);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([session.api.marketTemplate(id), session.api.marketAttributes({'status': 'active'})]);
      if (!mounted) return;
      final template = jmap(results[0]);
      setState(() {
        rows = [for (final r in jlist(template['attributes'])) {...r}];
        version = jint(jmap(template['category'])['template_version']);
        attributes = jlist(jmap(results[1])['attributes']);
      });
    } catch (e) {
      if (mounted) setState(() => loadError = e);
    }
  }

  void _change(Json row, Map<String, dynamic> patch) => setState(() {
        row
          ..addAll(patch)
          ..['own'] = true;
        changed = true;
      });

  Future<void> _save() async {
    final own = [for (final r in rows!) if (r['own'] == true) r];
    final body = [
      for (final (i, r) in own.indexed)
        {
          'attribute_id': jstr(jmap(r['attribute'])['id']),
          'role': jstr(r['role']),
          'required': r['required'] == true,
          'sort_order': i,
          'filterable': r['filterable'],
          'visible': r['visible'],
          'disabled': r['disabled'] == true,
          if (r['options'] != null) 'options': r['options'],
          if (r['default_value'] != null) 'default_value': r['default_value'],
        },
    ];
    final ok = await run(() async {
      final data = jmap(await session.api.saveMarketTemplate(id, body));
      if (mounted) {
        setState(() {
          rows = [for (final r in jlist(data['attributes'])) {...r}];
          version = jint(jmap(data['category'])['template_version']);
          changed = false;
        });
      }
    });
    if (ok && mounted) showToast(context, 'Fields saved.');
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final canWrite = session.can('categories:write');
    final list = rows;
    final unused = attributes.where((a) => !(list ?? const []).any((r) => jstr(jmap(r['attribute'])['id']) == jstr(a['id']))).toList();
    return SheetScaffold(
      title: 'Fields of ${jstr(widget.category['name'])}',
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        if (canWrite) BusyButton(label: 'Save', busy: busy, onPressed: changed ? _save : null),
      ],
      children: [
        if (loadError != null) ErrorNote(error: loadError),
        if (list == null && loadError == null) const LoadingBlock(),
        if (list != null) ...[
          Hint('Version $version. Fields marked "from a parent" come from the categories above; changing one here changes it for ${jstr(widget.category['name'])} and what is under it only.'),
          if (list.isEmpty) const Hint('No fields yet.'),
          for (final r in list)
            Builder(builder: (context) {
              final a = jmap(r['attribute']);
              final roles = a['customization'] == true
                  ? ['customization']
                  : a['variation_eligible'] == true
                      ? ['spec', 'variation']
                      : ['spec'];
              return Opacity(
                opacity: r['disabled'] == true ? 0.6 : 1,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(border: Border.all(color: p.border), borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(jstr(a['name']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.text)),
                      Text(jstr(a['type']), style: TextStyle(fontSize: 11, color: p.faint)),
                      if (r['inherited'] == true) const ToneBadge('from a parent', tone: Tone.blue),
                      if (r['inherited'] == true && r['own'] == true) const ToneBadge('changed here', tone: Tone.amber),
                    ]),
                    if (canWrite)
                      Wrap(spacing: 4, runSpacing: 0, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        DropdownButton<String>(
                          value: roles.contains(jstr(r['role'])) ? jstr(r['role']) : roles.first,
                          items: [for (final role in roles) DropdownMenuItem(value: role, child: Text(_roleLabel[role]!))],
                          onChanged: (v) => _change(r, {'role': v}),
                        ),
                        _check('Required', r['required'] == true, (v) => _change(r, {'required': v})),
                        if (jstr(r['role']) != 'customization') _check('Filter', r['filterable'] == true, (v) => _change(r, {'filterable': v})),
                        if (jstr(r['role']) == 'spec') _check('Shown', r['visible'] != false, (v) => _change(r, {'visible': v})),
                        if (r['inherited'] == true)
                          _check('Off here', r['disabled'] == true, (v) => _change(r, {'disabled': v}))
                        else
                          SmallButton('Remove', ghost: true, onPressed: () => setState(() {
                                list.remove(r);
                                changed = true;
                              })),
                      ]),
                  ]),
                ),
              );
            }),
          if (canWrite)
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: unused.any((a) => jstr(a['id']) == adding) ? adding : '',
                  decoration: InputDecoration(labelText: trn('Add a field')),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Choose')),
                    for (final a in unused) DropdownMenuItem(value: jstr(a['id']), child: Text('${jstr(a['name'])} (${jstr(a['type'])})', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => adding = v ?? ''),
                ),
              ),
              const SizedBox(width: 8),
              SmallButton('Add', icon: Icons.add, onPressed: adding.isEmpty
                  ? null
                  : () {
                      final a = attributes.firstWhere((x) => jstr(x['id']) == adding);
                      setState(() {
                        list.add({
                          'attribute': a,
                          'role': a['customization'] == true ? 'customization' : 'spec',
                          'required': false,
                          'filterable': a['filterable'],
                          'visible': a['visible'],
                          'disabled': false,
                          'inherited': false,
                          'own': true,
                        });
                        adding = '';
                        changed = true;
                      });
                    }),
            ]),
          if (actionError != null) ErrorNote(error: actionError),
        ],
      ],
    );
  }

  Widget _check(String label, bool value, ValueChanged<bool> onChanged) => InkWell(
        onTap: () => onChanged(!value),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Checkbox(value: value, visualDensity: VisualDensity.compact, onChanged: (v) => onChanged(v == true)),
          Text(label, style: const TextStyle(fontSize: 12)),
          const SizedBox(width: 4),
        ]),
      );
}

/* ------------------------------- attributes ------------------------------- */

const _types = [
  ('text', 'Short text'), ('long_text', 'Long text'), ('number', 'Whole number'), ('decimal', 'Number with decimals'),
  ('select', 'One from a list'), ('multi_select', 'Several from a list'), ('boolean', 'Yes or no'), ('date', 'Date'),
  ('color', 'Colour'), ('measurement', 'Measurement (number + unit)'), ('dimensions', 'Dimensions (W × H × D)'), ('range', 'Range (from – to)'),
];
String _typeLabel(String code) => _types.where((t) => t.$1 == code).firstOrNull?.$2 ?? code;
const _flags = [
  ('filterable', 'Customers can filter by it'), ('searchable', 'Search looks in it'), ('visible', 'Shown on the product page'),
  ('comparable', 'Used to compare products'), ('variation_eligible', 'Can be a buying option (size, colour…)'), ('customization', 'Customers type it in (engraving…)'),
];

class _AttributesTab extends StatefulWidget {
  const _AttributesTab();

  @override
  State<_AttributesTab> createState() => _AttributesTabState();
}

class _AttributesTabState extends State<_AttributesTab> {
  late final session = context.read<AdminSession>();
  String q = '';
  late final query = Query<Json>(() async => jmap(await session.api.marketAttributes({'q': q})), client: session.client);

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> _edit([Json? a]) async {
    final saved = await showAppSheet<bool>(context, _AttributeSheet(attribute: a ?? const {}));
    if (saved == true && mounted) showToast(context, 'Attribute saved.');
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final canWrite = session.can('categories:write');
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Attributes', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.text))),
          if (canWrite) WebButton(label: 'New attribute', icon: Icons.add, onPressed: () => _edit()),
        ]),
        const SizedBox(height: 4),
        const Hint('Reusable fields (brand, size, storage …). Give them to categories under Categories › Fields.'),
        const SizedBox(height: 8),
        TextField(
          decoration: InputDecoration(hintText: trn('Search attributes'), prefixIcon: const Icon(Icons.search)),
          onSubmitted: (v) {
            q = v.trim();
            query.load();
          },
        ),
        const SizedBox(height: 8),
        QueryView<Json>(
          query: query,
          builder: (context, data) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final a in jlist(data['attributes']))
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
                child: Row(children: [
                  Expanded(
                    child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(jstr(a['name']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.text)),
                      Text(
                        '${_typeLabel(jstr(a['type']))}${jlist(a['options']).isEmpty ? '' : ' · ${jlist(a['options']).length} choices'}${a['units'] is List && (a['units'] as List).isNotEmpty ? ' · ${(a['units'] as List).join(', ')}' : ''}',
                        style: TextStyle(fontSize: 11, color: p.faint),
                      ),
                      if (a['filterable'] == true) const ToneBadge('Filter', tone: Tone.blue),
                      if (a['variation_eligible'] == true) const ToneBadge('Option', tone: Tone.green),
                      if (a['customization'] == true) const ToneBadge('Typed in', tone: Tone.amber),
                      if (jstr(a['status']) != 'active') const ToneBadge('Off'),
                    ]),
                  ),
                  if (canWrite) SmallButton('Edit', onPressed: () => _edit(a)),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _AttributeSheet extends StatefulWidget {
  const _AttributeSheet({required this.attribute});
  final Json attribute;

  @override
  State<_AttributeSheet> createState() => _AttributeSheetState();
}

class _AttributeSheetState extends State<_AttributeSheet> with BusyState {
  Json get a => widget.attribute;
  bool get isNew => jstr(a['id']).isEmpty;
  late final name = TextEditingController(text: jstr(a['name']));
  late final description = TextEditingController(text: jstr(a['description']));
  late final options = TextEditingController(
    text: [for (final o in jlist(a['options'])) jstr(o['hex']).isEmpty ? jstr(o['value']) : '${jstr(o['value'])} ${jstr(o['hex'])}'].join('\n'),
  );
  late final units = TextEditingController(text: a['units'] is List ? (a['units'] as List).join(', ') : '');
  late final min = TextEditingController(text: a['min'] == null ? '' : '${a['min']}');
  late final max = TextEditingController(text: a['max'] == null ? '' : '${a['max']}');
  late final maxLength = TextEditingController(text: a['max_length'] == null ? '' : '${a['max_length']}');
  late String type = jstr(a['type'], 'text');
  late String status = jstr(a['status'], 'active');
  late final Map<String, bool> flags = {for (final (k, _) in _flags) k: k == 'visible' ? a['visible'] != false : a[k] == true};
  String confirmRemove = '';

  @override
  void dispose() {
    for (final t in [name, description, options, units, min, max, maxLength]) {
      t.dispose();
    }
    super.dispose();
  }

  bool get lists => ['select', 'multi_select', 'color'].contains(type);
  bool get measured => ['measurement', 'dimensions'].contains(type);
  bool get numeric => ['number', 'decimal', 'measurement', 'range'].contains(type);
  bool get texty => ['text', 'long_text'].contains(type);

  Future<void> submit({bool allowRemoving = false}) async {
    final api = context.read<AdminSession>().api;
    final hex = RegExp(r'^(.*?)\s+(#[0-9a-fA-F]{6})$');
    final body = <String, dynamic>{
      'name': name.text.trim(),
      'description': description.text.trim(),
      if (isNew) 'type': type,
      if (lists)
        'options': [
          for (final line in options.text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty))
            if (hex.firstMatch(line) case final m?) {'value': m.group(1), 'hex': m.group(2)} else {'value': line},
        ],
      if (measured) 'units': units.text,
      if (numeric) ...{'min': num.tryParse(min.text.trim()), 'max': num.tryParse(max.text.trim())},
      if (texty) 'max_length': int.tryParse(maxLength.text.trim()),
      ...flags,
      if (!isNew) 'status': status,
      if (allowRemoving) 'allow_removing_options': true,
    };
    setState(() => confirmRemove = '');
    final ok = await run(() => isNew ? api.createMarketAttribute(body) : api.updateMarketAttribute(jstr(a['id']), body));
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else if (actionError is ApiException && (actionError as ApiException).code == 'OPTION_IN_USE') {
      setState(() => confirmRemove = (actionError as ApiException).message);
    }
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
        title: isNew ? 'New attribute' : 'Edit ${jstr(a['name'])}',
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          BusyButton(label: 'Save', busy: busy, onPressed: name.text.trim().length < 2 ? null : () => submit()),
        ],
        children: [
          TextField(controller: name, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Name'), hintText: trn('e.g. Wattage'))),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: type,
            decoration: InputDecoration(labelText: trn('Type'), helperText: isNew ? null : trn('The type cannot change once made: make a new attribute instead.')),
            items: [for (final (k, l) in _types) DropdownMenuItem(value: k, child: Text(l))],
            onChanged: isNew ? (v) => setState(() => type = v ?? 'text') : null,
          ),
          if (lists)
            TextField(
              controller: options,
              minLines: 4,
              maxLines: 8,
              decoration: InputDecoration(labelText: trn('Choices'), helperText: trn(type == 'color' ? 'One per line, with its colour code if you like: "Red #d32f2f".' : 'One per line.')),
            ),
          if (measured) TextField(controller: units, decoration: InputDecoration(labelText: trn('Units'), helperText: trn('Separated by commas: cm, m'))),
          for (final (k, label) in _flags)
            CheckboxListTile(contentPadding: EdgeInsets.zero, dense: true, value: flags[k], onChanged: (v) => setState(() => flags[k] = v == true), title: Text(label)),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('More details (optional)'),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: spaced([
              TextField(controller: description, decoration: InputDecoration(labelText: trn('Description'))),
              if (numeric)
                Row(children: [
                  Expanded(child: TextField(controller: min, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Lowest')))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: max, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Highest')))),
                ]),
              if (texty) TextField(controller: maxLength, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Most characters'))),
              if (!isNew)
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: InputDecoration(labelText: trn('Status')),
                  items: const [
                    DropdownMenuItem(value: 'active', child: Text('In use')),
                    DropdownMenuItem(value: 'inactive', child: Text('Switched off (hidden everywhere)')),
                  ],
                  onChanged: (v) => setState(() => status = v ?? 'active'),
                ),
            ]),
          ),
          if (confirmRemove.isNotEmpty) ...[
            Note(confirmRemove),
            SmallButton('Remove them anyway', primary: true, onPressed: () => submit(allowRemoving: true)),
          ] else if (actionError != null)
            ErrorNote(error: actionError),
        ],
      );
}

/* -------------------------------- requests -------------------------------- */

const _statuses = [('pending', 'Waiting'), ('clarify', 'Asked for more'), ('approved', 'Added'), ('mapped', 'Sent to another'), ('rejected', 'Declined')];
String _statusLabel(String code) => _statuses.where((s) => s.$1 == code).firstOrNull?.$2 ?? code;

class _RequestsTab extends StatefulWidget {
  const _RequestsTab();

  @override
  State<_RequestsTab> createState() => _RequestsTabState();
}

class _RequestsTabState extends State<_RequestsTab> {
  late final session = context.read<AdminSession>();
  String status = 'pending';
  late final query = Query<Json>(() async => jmap(await session.api.categoryRequests({'status': status})), client: session.client);

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> _answer(Json r, String action) async {
    final tree = jlist(jmap(await session.api.marketCategories())['categories']);
    if (!mounted) return;
    final done = await showAppSheet<bool>(context, _AnswerSheet(request: r, action: action, all: _flatten(tree)));
    if (done == true && mounted) showToast(context, 'Answer sent.');
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final canWrite = session.can('categories:write');
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text("Shops' category requests", style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.text)),
        const SizedBox(height: 4),
        const Hint("A shop asks for a category it can't find. Add it, send the shop to an existing one, ask for more detail, or decline. The shop is told."),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (k, l) in [('', 'All'), ..._statuses])
            SmallButton(l, primary: status == k, onPressed: () {
              setState(() => status = k);
              query.load();
            }),
        ]),
        const SizedBox(height: 8),
        QueryView<Json>(
          query: query,
          builder: (context, data) {
            final requests = jlist(data['requests']);
            if (requests.isEmpty) return const EmptyState(icon: Icons.account_tree_outlined, title: 'No requests here');
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final r in requests)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(jstr(r['name']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.text)),
                      if (jmap(r['parent']).isNotEmpty) Text('inside ${jstr(jmap(r['parent'])['name'])}', style: TextStyle(fontSize: 12, color: p.muted)),
                      ToneBadge(_statusLabel(jstr(r['status'])), tone: jstr(r['status']) == 'pending' ? Tone.amber : jstr(r['status']) == 'rejected' ? Tone.red : Tone.blue),
                      Text(jstr(jmap(r['shop'])['name']), style: TextStyle(fontSize: 12, color: p.muted)),
                    ]),
                    if (jstr(r['reason']).isNotEmpty) Text(jstr(r['reason']), style: TextStyle(fontSize: 12, color: p.textSecondary)),
                    if (jstr(r['admin_note']).isNotEmpty) Text('Answer: ${jstr(r['admin_note'])}', style: TextStyle(fontSize: 12, color: p.muted)),
                    if (jmap(r['category']).isNotEmpty) Text('Category: ${jstr(jmap(r['category'])['name'])}', style: TextStyle(fontSize: 12, color: p.muted)),
                    if (canWrite && ['pending', 'clarify'].contains(jstr(r['status'])))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Wrap(spacing: 6, runSpacing: 6, children: [
                          SmallButton('Add it', primary: true, onPressed: () => _answer(r, 'approve')),
                          SmallButton('Use an existing one', onPressed: () => _answer(r, 'map')),
                          SmallButton('Ask for more', onPressed: () => _answer(r, 'clarify')),
                          SmallButton('Decline', ghost: true, onPressed: () => _answer(r, 'reject')),
                        ]),
                      ),
                  ]),
                ),
            ]);
          },
        ),
      ]),
    );
  }
}

const _answerTitle = {'approve': 'Add this category', 'map': 'Use an existing category', 'clarify': 'Ask the shop for more', 'reject': 'Decline'};

class _AnswerSheet extends StatefulWidget {
  const _AnswerSheet({required this.request, required this.action, required this.all});
  final Json request;
  final String action;
  final List<({String id, String label})> all;

  @override
  State<_AnswerSheet> createState() => _AnswerSheetState();
}

class _AnswerSheetState extends State<_AnswerSheet> with BusyState {
  Json get r => widget.request;
  late final name = TextEditingController(text: jstr(r['name']));
  final note = TextEditingController();
  late String parent = jstr(jmap(r['parent'])['id']);
  String category = '';

  bool get needsNote => widget.action == 'clarify' || widget.action == 'reject';

  @override
  void dispose() {
    name.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final api = context.read<AdminSession>().api;
    final ok = await run(() => api.reviewCategoryRequest(jstr(r['id']), {
          'action': widget.action,
          'note': note.text.trim(),
          if (widget.action == 'approve') ...{'name': name.text.trim(), 'parent_id': parent.isEmpty ? null : parent},
          if (widget.action == 'map') 'category_id': category,
        }));
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final ready = !(needsNote && note.text.trim().isEmpty) && !(widget.action == 'map' && category.isEmpty);
    DropdownButtonFormField<String> picker(String label, String value, String empty, ValueChanged<String> onChanged) => DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: widget.all.any((c) => c.id == value) ? value : '',
          decoration: InputDecoration(labelText: trn(label)),
          items: [
            DropdownMenuItem(value: '', child: Text(empty)),
            for (final c in widget.all) DropdownMenuItem(value: c.id, child: Text(c.label, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => onChanged(v ?? '')),
        );
    return SheetScaffold(
      title: _answerTitle[widget.action] ?? 'Answer',
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        BusyButton(label: 'Send', busy: busy, onPressed: ready ? submit : null),
      ],
      children: [
        Text('"${jstr(r['name'])}" from ${jstr(jmap(r['shop'])['name'])}'),
        if (widget.action == 'approve') ...[
          TextField(controller: name, decoration: InputDecoration(labelText: trn('Name'))),
          picker('Inside', parent, 'At the top', (v) => parent = v),
        ],
        if (widget.action == 'map') picker('Category', category, 'Choose', (v) => category = v),
        TextField(
          controller: note,
          minLines: 2,
          maxLines: 4,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: trn(needsNote ? 'Message to the shop' : 'Message to the shop (optional)')),
        ),
        if (actionError != null) ErrorNote(error: actionError),
      ],
    );
  }
}
