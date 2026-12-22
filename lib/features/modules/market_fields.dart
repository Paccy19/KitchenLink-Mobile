import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../../core/widgets/feedback.dart';

/// MARKETPLACE fields of a shop product (the website's MarketFields): its
/// global category, the specifications that category asks for, buying options
/// made from the category's choices (only the combinations the shop really
/// has: remove the others), and what customers may type in. The server checks
/// every value again.
class MarketValue {
  MarketValue({this.categoryId = '', Json? specs, List<String>? customizations})
      : specs = specs ?? {},
        customizations = customizations ?? [];
  String categoryId;
  Json specs;
  List<String> customizations;
}

/// "Electronics & Technology › Phones and Accessories", for every category in the tree.
List<({String id, String label})> flattenCategories(List<Json> nodes, [List<String> trail = const []]) => [
      for (final n in nodes) ...[
        (id: str(n['id']), label: [...trail, str(n['name'])].join(' › ')),
        ...flattenCategories(asJsonList(n['children']), [...trail, str(n['name'])]),
      ],
    ];

List<String> _optionsOf(Json entry) {
  final own = entry['options'];
  if (own is List && own.isNotEmpty) return [for (final o in own) '$o'];
  return [for (final o in asJsonList(asJson(entry['attribute'])['options'])) str(o['value'])];
}

class MarketFields extends ConsumerStatefulWidget {
  const MarketFields({super.key, required this.value, required this.onChanged, required this.onMakeOptions, this.optionsMade = 0});
  final MarketValue value;
  final VoidCallback onChanged;
  /// Every combination of the picked choices ({ slug: value } each); the form adds the new ones as options.
  final void Function(List<Map<String, String>> combos) onMakeOptions;
  final int optionsMade;

  @override
  ConsumerState<MarketFields> createState() => _MarketFieldsState();
}

class _MarketFieldsState extends ConsumerState<MarketFields> {
  List<Json>? _tree;
  List<Json>? _template;
  String _templateFor = '';
  String _error = '';
  bool _asking = false;
  // Option slug → values picked for the generator.
  final Map<String, List<String>> _choices = {};

  MarketValue get v => widget.value;

  @override
  void initState() {
    super.initState();
    _loadTree();
    if (v.categoryId.isNotEmpty) _loadTemplate(v.categoryId);
  }

  Future<void> _loadTree() async {
    try {
      final json = asJson(await ref.read(apiClientProvider).get('/vendor/store/market-categories'));
      if (mounted) setState(() => _tree = asJsonList(json['categories']));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _loadTemplate(String id) async {
    setState(() {
      _template = null;
      _templateFor = id;
    });
    if (id.isEmpty) return;
    try {
      final json = asJson(await ref.read(apiClientProvider).get('/vendor/store/market-categories/${Uri.encodeComponent(id)}/template'));
      if (mounted && _templateFor == id) setState(() => _template = asJsonList(json['attributes']));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _pickCategory(String id) {
    v
      ..categoryId = id
      ..specs = {}
      ..customizations = [];
    _choices.clear();
    widget.onChanged();
    _loadTemplate(id);
  }

  void _setSpec(String slug, Object? value) {
    if (value == null || (value is String && value.isEmpty) || (value is List && value.isEmpty)) {
      v.specs.remove(slug);
    } else {
      v.specs[slug] = value;
    }
    widget.onChanged();
    setState(() {});
  }

  void _make(List<Json> options) {
    final used = options.where((e) => (_choices[str(asJson(e['attribute'])['slug'])] ?? const []).isNotEmpty).toList();
    if (used.isEmpty) return;
    var combos = <Map<String, String>>[{}];
    for (final e in used) {
      final slug = str(asJson(e['attribute'])['slug']);
      combos = [
        for (final c in combos)
          for (final value in _choices[slug]!) {...c, slug: value},
      ];
    }
    widget.onMakeOptions(combos);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list = flattenCategories(_tree ?? const []);
    final template = _template;
    final specs = template?.where((e) => str(e['role']) == 'spec').toList() ?? const <Json>[];
    final options = template?.where((e) => str(e['role']) == 'variation').toList() ?? const <Json>[];
    final custom = template?.where((e) => str(e['role']) == 'customization').toList() ?? const <Json>[];
    Widget box(List<Widget> children) => Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(border: Border.all(color: theme.colorScheme.outlineVariant), borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: list.any((c) => c.id == v.categoryId) ? v.categoryId : '',
        decoration: InputDecoration(labelText: trn('Marketplace category'), helperText: trn('Where customers find it, and which details it asks for.')),
        items: [
          DropdownMenuItem(value: '', child: Text(_tree == null ? 'Loading…' : 'No marketplace category')),
          for (final c in list) DropdownMenuItem(value: c.id, child: Text(c.label, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: _tree == null ? null : (id) => _pickCategory(id ?? ''),
      ),
      if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error, style: TextStyle(color: theme.colorScheme.error, fontSize: 12))),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => setState(() => _asking = !_asking),
          child: Text(_asking ? 'Close' : "Can't find your category? Ask for one"),
        ),
      ),
      if (_asking) _AskCategory(list: list),
      if (template == null && v.categoryId.isNotEmpty) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
      if (specs.isNotEmpty)
        box([
          Text('Specifications', style: theme.textTheme.titleSmall),
          for (final e in specs)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SpecInput(
                key: ValueKey('${v.categoryId}-${str(asJson(e['attribute'])['slug'])}'),
                entry: e,
                value: v.specs[str(asJson(e['attribute'])['slug'])],
                onChanged: (value) => _setSpec(str(asJson(e['attribute'])['slug']), value),
              ),
            ),
        ]),
      if (options.isNotEmpty)
        box([
          Text('Make the options', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            'Pick the ${options.map((e) => str(asJson(e['attribute'])['name']).toLowerCase()).join(' and ')} you sell, then make the options. Remove any combination you don\'t have, and give each its price and stock under More details › Options.',
            style: theme.textTheme.bodySmall,
          ),
          for (final e in options) ...[
            const SizedBox(height: 10),
            Text('${str(asJson(e['attribute'])['name'])}${boolOf(e['required']) ? '' : ' (optional)'}', style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final o in _optionsOf(e))
                FilterChip(
                  label: Text(o),
                  selected: (_choices[str(asJson(e['attribute'])['slug'])] ?? const []).contains(o),
                  onSelected: (on) => setState(() {
                    final list = _choices.putIfAbsent(str(asJson(e['attribute'])['slug']), () => []);
                    on ? list.add(o) : list.remove(o);
                  }),
                ),
            ]),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: _choices.values.any((l) => l.isNotEmpty) ? () => _make(options) : null,
              icon: const Icon(Icons.auto_fix_high_outlined, size: 18),
              label: const Text('Make the options'),
            ),
          ),
          if (widget.optionsMade > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${widget.optionsMade} options made.', style: theme.textTheme.bodySmall)),
        ]),
      if (custom.isNotEmpty)
        box([
          Text('Customers can type in', style: theme.textTheme.titleSmall),
          for (final e in custom)
            Builder(builder: (context) {
              final a = asJson(e['attribute']);
              final slug = str(a['slug']);
              final required = boolOf(e['required']);
              final max = intOf(a['max_length']);
              return CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: required || v.customizations.contains(slug),
                onChanged: required
                    ? null
                    : (on) => setState(() {
                          on == true ? v.customizations.add(slug) : v.customizations.remove(slug);
                          widget.onChanged();
                        }),
                title: Text('${str(a['name'])}${max > 0 ? ' (up to $max characters)' : ''}${required ? ' · always asked' : ''}'),
              );
            }),
        ]),
    ]);
  }
}

/// One specification field, shaped by its type.
class SpecInput extends StatelessWidget {
  const SpecInput({super.key, required this.entry, required this.value, required this.onChanged});
  final Json entry;
  final Object? value;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final a = asJson(entry['attribute']);
    final type = str(a['type']);
    final name = str(a['name']);
    final label = '$name${boolOf(entry['required']) ? '' : ' (optional)'}';
    final units = stringList(a['units']);
    num? number(String t) => t.trim().isEmpty ? null : num.tryParse(t.trim());
    InputDecoration deco([String? text]) => InputDecoration(labelText: trn(text ?? label));
    const numeric = TextInputType.numberWithOptions(decimal: true);
    final map = value is Map ? (value as Map).cast<String, dynamic>() : <String, dynamic>{};

    switch (type) {
      case 'select' || 'color':
        final options = _optionsOf(entry);
        return DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: options.contains(value) ? value as String : '',
          decoration: deco(),
          items: [const DropdownMenuItem(value: '', child: Text('Choose')), for (final o in options) DropdownMenuItem(value: o, child: Text(o))],
          onChanged: (v) => onChanged(v),
        );
      case 'multi_select':
        final picked = value is List ? [for (final x in value as List) '$x'] : <String>[];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final o in _optionsOf(entry))
              FilterChip(
                label: Text(o),
                selected: picked.contains(o),
                onSelected: (on) => onChanged(on ? [...picked, o] : picked.where((x) => x != o).toList()),
              ),
          ]),
        ]);
      case 'boolean':
        return SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(name), value: value == true, onChanged: (on) => onChanged(on ? true : null));
      case 'measurement':
        final unit = str(map['unit'], units.isEmpty ? '' : units.first);
        return Row(children: [
          Expanded(
            child: TextFormField(
              initialValue: map['value'] == null ? '' : '${map['value']}',
              keyboardType: numeric,
              decoration: deco(),
              onChanged: (t) => onChanged(number(t) == null ? null : {'value': number(t), 'unit': unit}),
            ),
          ),
          if (units.isNotEmpty) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 96,
              child: DropdownButtonFormField<String>(
                initialValue: units.contains(unit) ? unit : units.first,
                decoration: deco('Unit'),
                items: [for (final u in units) DropdownMenuItem(value: u, child: Text(u))],
                onChanged: (u) => map['value'] == null ? null : onChanged({'value': map['value'], 'unit': u}),
              ),
            ),
          ],
        ]);
      case 'dimensions':
        final unit = str(map['unit'], units.isEmpty ? '' : units.first);
        void setPart(String k, Object? part) => onChanged({'width': map['width'], 'height': map['height'], 'depth': map['depth'], 'unit': unit, k: part});
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$label · width × height × depth', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 4),
          Row(children: [
            for (final k in ['width', 'height', 'depth']) ...[
              Expanded(
                child: TextFormField(
                  initialValue: map[k] == null ? '' : '${map[k]}',
                  keyboardType: numeric,
                  decoration: deco(k[0].toUpperCase() + k.substring(1)),
                  onChanged: (t) => setPart(k, number(t)),
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (units.isNotEmpty)
              SizedBox(
                width: 80,
                child: DropdownButtonFormField<String>(
                  initialValue: units.contains(unit) ? unit : units.first,
                  decoration: deco('Unit'),
                  items: [for (final u in units) DropdownMenuItem(value: u, child: Text(u))],
                  onChanged: (u) => setPart('unit', u),
                ),
              ),
          ]),
        ]);
      case 'range':
        return Row(children: [
          Expanded(
            child: TextFormField(
              initialValue: map['from'] == null ? '' : '${map['from']}',
              keyboardType: numeric,
              decoration: deco('$name from'),
              onChanged: (t) => onChanged({'from': number(t), 'to': map['to']}),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              initialValue: map['to'] == null ? '' : '${map['to']}',
              keyboardType: numeric,
              decoration: deco('To'),
              onChanged: (t) => onChanged({'from': map['from'], 'to': number(t)}),
            ),
          ),
        ]);
      case 'number' || 'decimal':
        return TextFormField(
          initialValue: value == null ? '' : '$value',
          keyboardType: type == 'decimal' ? numeric : TextInputType.number,
          decoration: deco(),
          onChanged: (t) => onChanged(number(t)),
        );
      case 'date':
        final day = DateTime.tryParse(str(value));
        return OutlinedButton.icon(
          onPressed: () async {
            final picked = await showDatePicker(context: context, initialDate: day ?? DateTime.now(), firstDate: DateTime(1990), lastDate: DateTime(2100));
            if (picked != null) onChanged('${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}');
          },
          onLongPress: () => onChanged(null),
          icon: const Icon(Icons.event_outlined, size: 18),
          label: Text(day == null ? '$label: choose a date' : '$label: ${str(value)}'),
        );
      default:
        final max = intOf(a['max_length']);
        return TextFormField(
          initialValue: value == null ? '' : '$value',
          maxLines: type == 'long_text' ? 3 : 1,
          maxLength: max > 0 ? max : null,
          decoration: deco(),
          onChanged: (t) => onChanged(t.trim().isEmpty ? null : t),
        );
    }
  }
}

const _requestStatus = {'pending': 'Waiting', 'approved': 'Added', 'mapped': 'Use another category', 'rejected': 'Declined', 'clarify': 'More detail needed'};

/// A shop asks for a category that isn't in the list; an administrator answers.
class _AskCategory extends ConsumerStatefulWidget {
  const _AskCategory({required this.list});
  final List<({String id, String label})> list;

  @override
  ConsumerState<_AskCategory> createState() => _AskCategoryState();
}

class _AskCategoryState extends ConsumerState<_AskCategory> {
  final _name = TextEditingController();
  final _reason = TextEditingController();
  String _parent = '';
  bool _busy = false;
  bool _sent = false;
  List<Json> _mine = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final json = asJson(await ref.read(apiClientProvider).get('/vendor/store/category-requests'));
      if (mounted) setState(() => _mine = asJsonList(json['requests']));
    } catch (_) {}
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    final done = await runAction(
      context,
      () => ref.read(apiClientProvider).post('/vendor/store/category-requests', data: {
        'name': _name.text.trim(),
        if (_parent.isNotEmpty) 'parent_id': _parent,
        'reason': _reason.text.trim(),
      }),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (done != null) {
        _sent = true;
        _name.clear();
        _reason.clear();
        _parent = '';
      }
    });
    if (done != null) _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: theme.colorScheme.outline), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Ask for a category', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        TextField(controller: _name, decoration: InputDecoration(labelText: trn('Category name'), hintText: trn('e.g. Drones')), onChanged: (_) => setState(() {})),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _parent,
          decoration: InputDecoration(labelText: trn('Inside (optional)')),
          items: [
            const DropdownMenuItem(value: '', child: Text('At the top')),
            for (final c in widget.list) DropdownMenuItem(value: c.id, child: Text(c.label, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (id) => setState(() => _parent = id ?? ''),
        ),
        const SizedBox(height: 8),
        TextField(controller: _reason, decoration: InputDecoration(labelText: trn('What you sell in it (optional)'))),
        if (_sent) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Sent. You will get a notification when an administrator answers.', style: TextStyle(color: Colors.green.shade800, fontSize: 12, fontWeight: FontWeight.w600))),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(onPressed: _busy || _name.text.trim().length < 2 ? null : _send, child: Text(_busy ? 'Sending…' : 'Send')),
        ),
        if (_mine.isNotEmpty) ...[
          const Divider(height: 20),
          for (final r in _mine)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${str(r['name'])}: ${_requestStatus[str(r['status'])] ?? str(r['status'])}'
                '${asJson(r['category']).isNotEmpty ? ' (${str(asJson(r['category'])['name'])})' : ''}'
                '${str(r['admin_note']).isNotEmpty ? '. ${str(r['admin_note'])}' : ''}',
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ]),
    );
  }
}
