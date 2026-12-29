import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import '../../neighbour/service_menu_parts.dart';
import '../../state/admin_session.dart';
import '../../ui/format.dart';
import '../../ui/query.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// Operations → Nearby services (the website's AdminServiceCatalogPage): the
/// categories providers list under, the default services (templates) they
/// start from, the services providers made themselves (to review) and the
/// platform switches. Changes are for the owner (super admin); others see.
class ServiceCatalogPage extends StatefulWidget {
  const ServiceCatalogPage({super.key, this.initialTab});
  final String? initialTab;

  @override
  State<ServiceCatalogPage> createState() => _ServiceCatalogPageState();
}

const _tabs = [('categories', 'Categories'), ('templates', 'Default services'), ('custom', 'Services to review'), ('vehicles', 'Rental cars'), ('switches', 'Switches')];

class _ServiceCatalogPageState extends State<ServiceCatalogPage> {
  late final session = context.read<AdminSession>();
  late String tab = _tabs.any((t) => t.$1 == widget.initialTab) ? widget.initialTab! : 'categories';
  late final catalog = Query<Json>(() async => jmap(await session.api.serviceCatalog()), client: session.client);

  @override
  void dispose() {
    catalog.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageBody(onRefresh: catalog.load, children: [
        const PageHeader(title: 'Nearby services', description: 'What providers of nearby services can offer: categories, default services, their own services and the switches.'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (id, label) in _tabs) SmallButton(label, primary: tab == id, onPressed: () => setState(() => tab = id)),
        ]),
        if (tab == 'custom')
          const _CustomServices()
        else if (tab == 'vehicles')
          const _RentalVehicles()
        else
          QueryView<Json>(
            query: catalog,
            builder: (context, data) => switch (tab) {
              'templates' => _Templates(data: data, canEdit: session.isOwner, onSaved: catalog.load),
              'switches' => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _Switches(settings: jmap(data['settings']), canEdit: session.isOwner, onSaved: catalog.load),
                  const SizedBox(height: 12),
                  _Currencies(saved: jlist(jmap(data['settings'])['currencies']), canEdit: session.isOwner, onSaved: catalog.load),
                ]),
              _ => _Categories(data: data, canEdit: session.isOwner, onSaved: catalog.load),
            },
          ),
      ]);
}

List<String> _strings(Object? v) => [for (final x in (v is List ? v : const [])) '$x'];

/* ------------------------------- categories ------------------------------- */

class _Categories extends StatelessWidget {
  const _Categories({required this.data, required this.canEdit, required this.onSaved});
  final Json data;
  final bool canEdit;
  final Future<void> Function() onSaved;

  Future<void> _edit(BuildContext context, Json? category) async {
    final saved = await showAppSheet<bool>(context, _CategorySheet(category: category, models: _strings(data['pricing_models'])));
    if (saved == true) await onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final categories = jlist(data['categories']);
    final templates = jlist(data['templates']);
    final models = _strings(data['pricing_models']);
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('What providers list their services under. Switching a category off hides it and its services.', style: TextStyle(fontSize: 12, color: p.muted)),
        if (canEdit) Align(alignment: Alignment.centerLeft, child: SmallButton('Add a category', icon: Icons.add, primary: true, onPressed: () => _edit(context, null))),
        const SizedBox(height: 8),
        for (final c in categories)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: p.divider)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(jstr(c['name']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text))),
                ToneBadge(c['active'] == true ? 'On' : 'Off', tone: c['active'] == true ? Tone.green : Tone.slate),
              ]),
              Text('${jstr(c['key'])} · ${templates.where((t) => jstr(t['category']) == jstr(c['key'])).length} ${tr('default services')}', style: TextStyle(fontSize: 12, color: p.muted)),
              const SizedBox(height: 4),
              Text(
                _strings(c['pricing_models']).length == models.length ? tr('Every way of pricing') : _strings(c['pricing_models']).map((m) => tr(smModelLabel[m] ?? m)).join(' · '),
                style: TextStyle(fontSize: 12, color: p.text),
              ),
              Text(c['allow_custom'] == true ? 'Providers may add their own services' : 'Default services only', style: TextStyle(fontSize: 12, color: p.text)),
              if (canEdit) Padding(padding: const EdgeInsets.only(top: 8), child: SmallButton('Edit', onPressed: () => _edit(context, c))),
            ]),
          ),
      ]),
    );
  }
}

class _CategorySheet extends StatefulWidget {
  const _CategorySheet({this.category, required this.models});
  final Json? category;
  final List<String> models;

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> with BusyState {
  Json? get c => widget.category;
  final key = TextEditingController();
  late final name = TextEditingController(text: jstr(c?['name']));
  late final description = TextEditingController(text: jstr(c?['description']));
  late final sort = TextEditingController(text: '${c?['sort'] ?? 100}');
  late bool active = c == null || c!['active'] == true;
  late bool allowCustom = c == null || c!['allow_custom'] == true;
  late Set<String> allowed = {...(c == null ? widget.models : _strings(c!['pricing_models']))};

  @override
  void dispose() {
    for (final t in [key, name, description, sort]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    final api = context.read<AdminSession>().api;
    final body = <String, dynamic>{
      'name': name.text.trim(),
      'description': description.text.trim(),
      'sort': int.tryParse(sort.text) ?? 0,
      'active': active,
      'allow_custom': allowCustom,
      'pricing_models': allowed.toList(),
    };
    final ok = await run(() => c != null ? api.updateServiceCategory(jstr(c!['key']), body) : api.createServiceCategory({...body, 'key': key.text.trim()}));
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
        title: c == null ? tr('Add a category') : '${tr('Edit')} ${jstr(c!['name'])}',
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          BusyButton(label: 'Save', busy: busy, onPressed: submit),
        ],
        children: [
          if (c == null)
            TextField(
              controller: key,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[a-z0-9_]')), LengthLimitingTextInputFormatter(40)],
              decoration: InputDecoration(labelText: trn('Key'), helperText: trn('Small letters, numbers and _ (for example tailoring). It never changes.')),
            ),
          TextField(controller: name, inputFormatters: [LengthLimitingTextInputFormatter(40)], decoration: InputDecoration(labelText: trn('Name'))),
          TextField(controller: description, minLines: 2, maxLines: 3, inputFormatters: [LengthLimitingTextInputFormatter(200)], decoration: InputDecoration(labelText: trn('Description (optional)'))),
          TextField(controller: sort, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)], decoration: InputDecoration(labelText: trn('Order (smaller first)'))),
          const Text('Ways of pricing allowed', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          for (final m in widget.models)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: allowed.contains(m),
              onChanged: (on) => setState(() => on == true ? allowed.add(m) : allowed.remove(m)),
              title: Text(smModelLabel[m] ?? m),
            ),
          CheckboxListTile(contentPadding: EdgeInsets.zero, value: allowCustom, onChanged: (v) => setState(() => allowCustom = v == true), title: const Text('Providers may add their own services')),
          CheckboxListTile(contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => setState(() => active = v == true), title: const Text('On (shown to providers and customers)')),
          if (actionError != null) ErrorNote(error: actionError),
        ],
      );
}

/* ------------------------------- templates ------------------------------- */

class _Templates extends StatefulWidget {
  const _Templates({required this.data, required this.canEdit, required this.onSaved});
  final Json data;
  final bool canEdit;
  final Future<void> Function() onSaved;

  @override
  State<_Templates> createState() => _TemplatesState();
}

class _TemplatesState extends State<_Templates> {
  late String category = jstr(jlist(widget.data['categories']).firstOrNull?['key']);

  Future<void> _edit(Json? template) async {
    final saved = await showAppSheet<String>(context, _TemplateSheet(template: template, categories: jlist(widget.data['categories']), category: category));
    if (saved != null) {
      // Show the list the service was saved in.
      setState(() => category = saved);
      await widget.onSaved();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final categories = jlist(widget.data['categories']);
    final list = jlist(widget.data['templates']).where((t) => jstr(t['category']) == category).toList();
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('What providers start from when they add a service. Changing one never changes the services providers already added.', style: TextStyle(fontSize: 12, color: p.muted)),
        if (widget.canEdit) Align(alignment: Alignment.centerLeft, child: SmallButton('Add a default service', icon: Icons.add, primary: true, onPressed: () => _edit(null))),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: categories.any((c) => jstr(c['key']) == category) ? category : null,
          decoration: InputDecoration(labelText: trn('Category')),
          items: [for (final c in categories) DropdownMenuItem(value: jstr(c['key']), child: Text(jstr(c['name'])))],
          onChanged: (v) => setState(() => category = v ?? category),
        ),
        const SizedBox(height: 10),
        if (list.isEmpty)
          const EmptyState(icon: Icons.content_cut_rounded, title: 'No default services here yet', description: '')
        else
          for (final t in list)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: p.divider)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(jstr(t['name']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text))),
                  ToneBadge(t['active'] == true ? 'On' : 'Off', tone: t['active'] == true ? Tone.green : Tone.slate),
                ]),
                Text('${tr(smModelLabel[jstr(jmap(t['pricing'])['model'])] ?? '')} · ${smDuration(jint(t['duration_minutes']))} · ${tr('version')} ${jint(t['version'], 1)}', style: TextStyle(fontSize: 12, color: p.muted)),
                Text(jstr(t['price_label']), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.text)),
                Text(
                  '${jlist(t['option_groups']).length} ${tr('choices')} · ${jlist(t['add_ons']).length} ${tr('extras')} · ${jlist(t['quantities']).length} ${tr('counted items')} · ${jlist(t['requirements']).length} ${tr('questions')}',
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
                if (widget.canEdit) Padding(padding: const EdgeInsets.only(top: 8), child: SmallButton('Edit', onPressed: () => _edit(t))),
              ]),
            ),
      ]),
    );
  }
}

/// Pops with the category the default service was saved in.
class _TemplateSheet extends StatefulWidget {
  const _TemplateSheet({this.template, required this.categories, required this.category});
  final Json? template;
  final List<Json> categories;
  final String category;

  @override
  State<_TemplateSheet> createState() => _TemplateSheetState();
}

class _TemplateSheetState extends State<_TemplateSheet> with BusyState {
  Json? get t => widget.template;
  late String category = t != null ? jstr(t!['category']) : widget.category;
  late final name = TextEditingController(text: jstr(t?['name']));
  late final description = TextEditingController(text: jstr(t?['description']));
  late bool active = t == null || t!['active'] == true;
  late Json config = t != null ? smConfigOf(t!) : {...smConfigOf(const {}), 'pricing': {'model': 'FIXED', 'price_rwf': 1000}};

  @override
  void dispose() {
    name.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final api = context.read<AdminSession>().api;
    final body = <String, dynamic>{'category': category, 'name': name.text.trim(), 'description': description.text.trim(), 'active': active, ...smConfigBody(config)};
    final ok = await run(() => t != null ? api.updateServiceTemplate(jstr(t!['id']), body) : api.createServiceTemplate(body));
    if (ok && mounted) Navigator.pop(context, category);
  }

  @override
  Widget build(BuildContext context) {
    final models = _strings(widget.categories.where((c) => jstr(c['key']) == category).firstOrNull?['pricing_models']);
    return SheetScaffold(
      title: t == null ? tr('Add a default service') : '${tr('Edit')} ${jstr(t!['name'])}',
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        BusyButton(label: 'Save', busy: busy, onPressed: submit),
      ],
      children: [
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: widget.categories.any((c) => jstr(c['key']) == category) ? category : null,
          decoration: InputDecoration(labelText: trn('Category')),
          items: [for (final c in widget.categories) DropdownMenuItem(value: jstr(c['key']), child: Text(jstr(c['name'])))],
          onChanged: (v) => setState(() => category = v ?? category),
        ),
        TextField(controller: name, inputFormatters: [LengthLimitingTextInputFormatter(60)], decoration: InputDecoration(labelText: trn('Name'))),
        TextField(controller: description, minLines: 2, maxLines: 3, inputFormatters: [LengthLimitingTextInputFormatter(300)], decoration: InputDecoration(labelText: trn('Description (optional)'))),
        ServiceConfigEditor(value: config, onChanged: (v) => setState(() => config = v), models: models.isEmpty ? null : models),
        CheckboxListTile(contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => setState(() => active = v == true), title: const Text('On (providers can add it)')),
        if (actionError != null) ErrorNote(error: actionError),
      ],
    );
  }
}

/* -------------------------------- switches -------------------------------- */

const _switches = [
  ('custom_services', 'Providers may add their own services', 'Off: providers add services from the default list only.'),
  ('quotations', 'Quotations', 'Off: providers cannot price a service by quotation.'),
  ('multi_service', 'Several services in one booking', 'Off: customers book one service at a time.'),
  ('teams', 'Teams', 'Off: providers cannot add team members, and customers cannot choose who serves them.'),
  ('discounts', 'Discounts', 'Off: discounts stop applying and providers cannot add new ones. Bookings already made keep their price.'),
  ('car_rental', 'Car rental', 'Off: nobody can browse, list or rent cars. Rentals already made carry on.'),
  ('car_rental_review', 'Check new rental cars first', 'On: a new car waits in Rental cars until KitchenLink activates it.'),
];

class _Switches extends StatefulWidget {
  const _Switches({required this.settings, required this.canEdit, required this.onSaved});
  final Json settings;
  final bool canEdit;
  final Future<void> Function() onSaved;

  @override
  State<_Switches> createState() => _SwitchesState();
}

class _SwitchesState extends State<_Switches> with BusyState {
  Future<void> _set(String key, bool on) async {
    final api = context.read<AdminSession>().api;
    if (await run(() => api.updateServiceSettings({key: on}))) await widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Switches for every provider of nearby services.', style: TextStyle(fontSize: 12, color: p.muted)),
        for (final (key, label, hint) in _switches)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: widget.settings[key] == true,
            onChanged: !widget.canEdit || busy ? null : (on) => _set(key, on),
            title: Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: p.text)),
            subtitle: Text(hint, style: TextStyle(fontSize: 12, color: p.muted)),
          ),
        if (!widget.canEdit) Text('Only the owner can change these.', style: TextStyle(fontSize: 12, color: p.muted)),
        if (actionError != null) ErrorNote(error: actionError),
      ]),
    );
  }
}

/* -------------------------- prices in other currencies -------------------------- */

// The currencies the server accepts (serviceCurrencies.js KNOWN).
const _currencyNames = {
  'USD': 'US dollar', 'EUR': 'Euro', 'GBP': 'British pound', 'KES': 'Kenyan shilling', 'UGX': 'Ugandan shilling', 'TZS': 'Tanzanian shilling',
  'BIF': 'Burundian franc', 'CDF': 'Congolese franc', 'ZAR': 'South African rand', 'AED': 'UAE dirham', 'CNY': 'Chinese yuan', 'INR': 'Indian rupee',
};

/// Prices also shown in other currencies, at the rate set here (display only:
/// money stays RWF). The website's Currencies card.
class _Currencies extends StatefulWidget {
  const _Currencies({required this.saved, required this.canEdit, required this.onSaved});
  final List<Json> saved;
  final bool canEdit;
  final Future<void> Function() onSaved;

  @override
  State<_Currencies> createState() => _CurrenciesState();
}

class _CurrencyRow {
  _CurrencyRow(this.code, String rate, this.active, this.updatedAt) : rate = TextEditingController(text: rate);
  String code;
  final TextEditingController rate;
  bool active;
  final Object? updatedAt;
}

class _CurrenciesState extends State<_Currencies> with BusyState {
  List<_CurrencyRow>? _rows;

  List<_CurrencyRow> get _list => _rows ??= [
        for (final c in widget.saved) _CurrencyRow(jstr(c['code']), _rate(c['rwf_per_unit']), c['active'] != false, c['updated_at']),
      ];
  bool _editing = false;

  static String _rate(Object? v) {
    final n = jnum(v);
    return n == n.roundToDouble() ? n.toInt().toString() : n.toString();
  }

  @override
  void didUpdateWidget(covariant _Currencies old) {
    super.didUpdateWidget(old);
    if (!_editing) _rows = null;
  }

  @override
  void dispose() {
    for (final r in _rows ?? const <_CurrencyRow>[]) {
      r.rate.dispose();
    }
    super.dispose();
  }

  void _change(VoidCallback fn) => setState(() {
        _list;
        fn();
        _editing = true;
      });

  Future<void> _save() async {
    final body = {
      'currencies': [for (final r in _list) {'code': r.code, 'rwf_per_unit': num.tryParse(r.rate.text.trim()) ?? 0, 'active': r.active}],
    };
    final api = context.read<AdminSession>().api;
    if (await run(() => api.updateServiceSettings(body))) {
      setState(() {
        _editing = false;
        _rows = null;
      });
      await widget.onSaved();
    }
  }

  String? _fieldError(int i, String key) {
    final e = actionError;
    return e is ApiException ? (e.details['currencies.$i.$key'] as String?) : null;
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final list = _list;
    final unused = _currencyNames.keys.where((k) => !list.any((r) => r.code == k)).toList();
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Prices in other currencies', style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
        const SizedBox(height: 2),
        Text('Customers can choose to see prices also in these currencies, for example “≈ \$5.52”. Everything is still booked and paid in RWF.', style: TextStyle(fontSize: 12, color: p.muted)),
        const SizedBox(height: 8),
        if (list.isEmpty) Text('None yet: prices show in RWF only.', style: TextStyle(fontSize: 12, color: p.muted)),
        for (final (i, r) in list.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('currency-code-$i-${r.code}'),
                    initialValue: r.code,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('Currency'), errorText: _fieldError(i, 'code')),
                    items: [
                      for (final code in [r.code, ...unused]) DropdownMenuItem(value: code, child: Text('$code · ${_currencyNames[code] ?? code}', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: !widget.canEdit ? null : (v) => _change(() => r.code = v ?? r.code),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: ValueKey('currency-rate-$i'),
                    controller: r.rate,
                    enabled: widget.canEdit,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]')), LengthLimitingTextInputFormatter(12)],
                    decoration: InputDecoration(labelText: tr('RWF for 1 ${r.code}'), errorText: _fieldError(i, 'rwf_per_unit')),
                    onChanged: (_) => _change(() {}),
                  ),
                ),
              ]),
              Row(children: [
                Switch(value: r.active, onChanged: !widget.canEdit ? null : (on) => _change(() => r.active = on)),
                Text(r.active ? 'Shown' : 'Hidden', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.text)),
                const Spacer(),
                if (widget.canEdit) SmallButton('Remove', ghost: true, onPressed: () => _change(() => list.removeAt(i))),
              ]),
              if (r.updatedAt != null && !_editing) Text('Rate set ${formatDate(r.updatedAt, withTime: false)}', style: TextStyle(fontSize: 11, color: p.muted)),
            ]),
          ),
        if (widget.canEdit)
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (unused.isNotEmpty && list.length < 10) SmallButton('Add a currency', icon: Icons.add, onPressed: () => _change(() => list.add(_CurrencyRow(unused.first, '', true, null)))),
            if (_editing) ...[
              SmallButton('Save currencies', primary: true, onPressed: busy ? null : _save),
              SmallButton('Cancel', ghost: true, onPressed: () => setState(() {
                    _editing = false;
                    _rows = null;
                    actionError = null;
                  })),
            ],
          ]),
        if (actionError != null) ErrorNote(error: actionError),
      ]),
    );
  }
}

/* ----------------------------- custom services ----------------------------- */

const _review = {'pending': 'To review', 'kept': 'Kept', 'paused': 'Paused'};

class _CustomServices extends StatefulWidget {
  const _CustomServices();

  @override
  State<_CustomServices> createState() => _CustomServicesState();
}

class _CustomServicesState extends State<_CustomServices> with BusyState {
  late final session = context.read<AdminSession>();
  String review = 'pending';
  late final query = Query<Json>(() async => jmap(await session.api.customServices({'review': review.isEmpty ? null : review})), client: session.client);

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> _decide(Json s, String decision, [String? note]) async {
    if (await run(() => session.api.reviewCustomService(jstr(s['id']), {'decision': decision, 'note': ?note}))) await query.load();
  }

  Future<void> _pause(Json s) async {
    final note = await showAppSheet<String>(context, _PauseSheet(name: jstr(s['name'])));
    if (note != null) await _decide(s, 'pause', note);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Services not made from a default service. They are live while they wait; pause one with a reason the provider sees.', style: TextStyle(fontSize: 12, color: p.muted)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (key, label) in [..._review.entries.map((e) => (e.key, e.value)), ('', 'All')])
            SmallButton(label, primary: review == key, onPressed: () {
              setState(() => review = key);
              query.load();
            }),
        ]),
        if (actionError != null) ErrorNote(error: actionError),
        const SizedBox(height: 10),
        QueryView<Json>(
          query: query,
          builder: (context, data) {
            final services = jlist(data['services']);
            if (services.isEmpty) return const EmptyState(icon: Icons.content_cut_rounded, title: 'Nothing here', description: '');
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final s in services)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: p.divider)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(jstr(s['name']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text))),
                      ToneBadge(
                        _review[jstr(jmap(s['review'])['status'])] ?? jstr(jmap(s['review'])['status']),
                        tone: switch (jstr(jmap(s['review'])['status'])) { 'paused' => Tone.red, 'kept' => Tone.green, _ => Tone.amber },
                      ),
                    ]),
                    Text(
                      '${jstr(s['category_label'])} · ${jstr(jmap(s['provider'])['display_name'])} (@${jstr(jmap(s['provider'])['handle'])}) · ${formatDate(s['created_at'])}',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    Text('${jstr(s['price_label'])} · ${smDuration(jint(s['duration_minutes']))}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.text)),
                    if (jstr(s['description']).isNotEmpty) Text(jstr(s['description']), style: TextStyle(fontSize: 12, color: p.text)),
                    if (jstr(jmap(s['review'])['note']).isNotEmpty) Text('${tr('Note:')} ${jstr(jmap(s['review'])['note'])}', style: TextStyle(fontSize: 12, color: Colors.red.shade700)),
                    if (session.isOwner)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(spacing: 8, runSpacing: 8, children: [
                          if (jstr(jmap(s['review'])['status']) != 'kept') SmallButton('Keep', onPressed: busy ? null : () => _decide(s, 'keep')),
                          if (jstr(jmap(s['review'])['status']) != 'paused') SmallButton('Pause', danger: true, onPressed: busy ? null : () => _pause(s)),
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

/* ------------------------------- rental cars ------------------------------- */

const _carReview = {'pending': 'Waiting for a check', 'active': 'Active', 'paused': 'Paused'};
const _carStatus = {'available': 'Available', 'reserved': 'Reserved', 'rented': 'Rented', 'maintenance': 'In maintenance', 'inactive': 'Not offered'};

/// Car rental (the backend's CAR_RENTAL.md, the website's RentalVehicles):
/// every listed car; activate a car waiting for a check, or pause one with a
/// reason the owner sees.
class _RentalVehicles extends StatefulWidget {
  const _RentalVehicles();

  @override
  State<_RentalVehicles> createState() => _RentalVehiclesState();
}

class _RentalVehiclesState extends State<_RentalVehicles> with BusyState {
  late final session = context.read<AdminSession>();
  String review = '';
  final q = TextEditingController();
  late final query = Query<Json>(
    () async => jmap(await session.api.rentalVehicles({'review': review.isEmpty ? null : review, 'q': q.text.trim().isEmpty ? null : q.text.trim()})),
    client: session.client,
  );

  @override
  void dispose() {
    query.dispose();
    q.dispose();
    super.dispose();
  }

  Future<void> _decide(Json v, String decision, [String? note]) async {
    if (await run(() => session.api.reviewRentalVehicle(jstr(v['id']), {'decision': decision, 'note': ?note}))) await query.load();
  }

  Future<void> _pause(Json v) async {
    final note = await showAppSheet<String>(context, _PauseSheet(name: jstr(v['title']), who: 'Why? The owner sees this.'));
    if (note != null) await _decide(v, 'pause', note);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Cars listed for rent in Nearby services. Rentals are under Money → Service bookings.', style: TextStyle(fontSize: 12, color: p.muted)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (key, label) in [('', 'All'), ..._carReview.entries.map((e) => (e.key, e.value))])
            SmallButton(label, primary: review == key, onPressed: () {
              setState(() => review = key);
              query.load();
            }),
        ]),
        const SizedBox(height: 8),
        TextField(
          controller: q,
          inputFormatters: [LengthLimitingTextInputFormatter(40)],
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => query.load(),
          decoration: InputDecoration(isDense: true, hintText: trn('Car, place or plate'), prefixIcon: const Icon(Icons.search, size: 18)),
        ),
        if (actionError != null) ErrorNote(error: actionError),
        const SizedBox(height: 10),
        QueryView<Json>(
          query: query,
          builder: (context, data) {
            final items = jlist(data['items']);
            final off = jmap(data['settings'])['car_rental'] == false;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (off) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Car rental is switched off (Switches).', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.amber.shade800))),
              if (items.isEmpty) const EmptyState(icon: Icons.directions_car_rounded, title: 'No cars', description: ''),
              for (final v in items)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: p.divider)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${jstr(v['title'])} · ${jstr(v['registration'])}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text))),
                      ToneBadge(
                        _carReview[jstr(jmap(v['review'])['status'])] ?? jstr(jmap(v['review'])['status']),
                        tone: switch (jstr(jmap(v['review'])['status'])) { 'paused' => Tone.red, 'active' => Tone.green, _ => Tone.amber },
                      ),
                    ]),
                    Text(
                      '${jstr(jmap(v['provider'])['display_name'])} (@${jstr(jmap(v['provider'])['handle'])}) · ${tr(jstr(v['category_label']))} · ${formatDate(v['created_at'])}',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    Text('${jstr(v['from_label'])}${jint(v['deposit_rwf']) > 0 ? ' · ${tr('deposit')} ${formatRwf(v['deposit_rwf'])}' : ''}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.text)),
                    Text(
                      '${tr(_carStatus[jstr(v['status'])] ?? jstr(v['status']))} · ${jint(v['rentals_count'])} ${tr('rentals')}${v['published'] == false ? ' · ${tr('hidden by the owner')}' : ''}',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    if (jstr(jmap(v['review'])['note']).isNotEmpty) Text('${tr('Note:')} ${jstr(jmap(v['review'])['note'])}', style: TextStyle(fontSize: 12, color: Colors.red.shade700)),
                    if (session.isOwner)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(spacing: 8, runSpacing: 8, children: [
                          if (jstr(jmap(v['review'])['status']) != 'active') SmallButton('Activate', onPressed: busy ? null : () => _decide(v, 'activate')),
                          if (jstr(jmap(v['review'])['status']) != 'paused') SmallButton('Pause', danger: true, onPressed: busy ? null : () => _pause(v)),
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

/// Pops with the reason the provider sees.
class _PauseSheet extends StatefulWidget {
  const _PauseSheet({required this.name, this.who = 'Why? The provider sees this.'});
  final String name;
  final String who;

  @override
  State<_PauseSheet> createState() => _PauseSheetState();
}

class _PauseSheetState extends State<_PauseSheet> {
  final note = TextEditingController();

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
        title: '${tr('Pause')} ${widget.name}',
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: note.text.trim().length < 3 ? null : () => Navigator.pop(context, note.text.trim()),
            child: const Text('Pause it'),
          ),
        ],
        children: [
          TextField(
            controller: note,
            minLines: 3,
            maxLines: 4,
            inputFormatters: [LengthLimitingTextInputFormatter(300)],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: trn(widget.who)),
          ),
        ],
      );
}
