part of 'services_screen.dart';

/* ------------------------------ my services ------------------------------ */

/// The provider's menu (the website's MyServices): the menu settings, the
/// default services to add ("Add from the list"), their own services, drafts
/// and anything KitchenLink paused.
class _MyServices extends StatefulWidget {
  const _MyServices({required this.api});
  final NeighbourApi api;

  @override
  State<_MyServices> createState() => _MyServicesState();
}

class _MyServicesState extends State<_MyServices> {
  Json? _data;
  String _loadError = '';
  String _error = '';

  Json get _menu => nbMap(_data?['menu']);
  Json get _settings => nbMap(_data?['settings']);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.myServiceMenu();
      if (mounted) {
        setState(() {
          _data = data;
          _loadError = '';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loadError = nbError(e));
    }
  }

  Future<void> _edit({Json? service, Json? template, List<Json>? templates, String categoryName = ''}) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _ServiceForm(api: widget.api, service: service, template: template, templates: templates, categoryName: categoryName, team: nbList(_menu['team']), settings: _settings),
    ));
    if (saved == true) _load();
  }

  Future<void> _pickTemplate() async {
    final picked = await Navigator.of(context).push<Json>(MaterialPageRoute(builder: (_) => _TemplatePicker(api: widget.api)));
    if (picked == null || !mounted) return;
    // Several ticked: one service whose types they are; one: that service, as before.
    if (picked['combined'] == true) {
      await _edit(templates: nbList(picked['templates']), categoryName: nbStr(picked['category_name']));
    } else {
      await _edit(template: picked);
    }
  }

  Future<void> _act(Future<Json> Function() action) async {
    setState(() => _error = '');
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    }
  }

  Widget? _statusChip(BuildContext context, Json s) {
    final c = nbColors(context);
    Widget chip(String text, Color bg, Color fg) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
          child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
        );
    final review = nbMap(s['review']);
    if (review['status'] == 'paused') {
      final note = nbStr(review['note']);
      return chip(note.isNotEmpty ? '${tr('Paused by KitchenLink:')} $note' : tr('Paused by KitchenLink'), c.dangerSoft, c.danger);
    }
    if (s['status'] == 'draft') return chip(tr('Draft'), c.warningSoft, c.warning);
    if (s['status'] != 'active') return chip(tr('Paused'), c.fill, c.inkSecondary);
    return null;
  }

  /// A saved discount that is not running now, and why (the server decides
  /// when it runs; dates are Rwanda days).
  Widget? _discountChip(BuildContext context, Json s) {
    final d = nbMap(s['discount']);
    if (d.isEmpty || s['discount_active'] == true) return null;
    final c = nbColors(context);
    final today = DateTime.now().toUtc().add(const Duration(hours: 2)).toIso8601String().substring(0, 10);
    final starts = nbStr(d['starts_on']);
    final ends = nbStr(d['ends_on']);
    final text = starts.isNotEmpty && starts.compareTo(today) > 0
        ? 'Discount from ${starts.split('-').reversed.join('/')}'
        : ends.isNotEmpty && ends.compareTo(today) < 0
            ? 'Discount ended'
            : 'Discount paused by KitchenLink';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.inkSecondary)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    if (_data == null) {
      return Center(child: _loadError.isEmpty ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(16), child: Text(_loadError, style: TextStyle(color: c.danger))));
    }
    final services = nbList(_data?['services']);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
        _MenuSettings(key: ValueKey('menu-${_menu['published']}'), api: widget.api, menu: _menu, settings: _settings, onSaved: _load),
        const SizedBox(height: 12),
        Text('Your services, with your own prices.', style: KLType.body(c.inkSecondary)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(onPressed: _pickTemplate, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add from the list')),
          if (_settings['custom_services'] != false)
            OutlinedButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add your own')),
        ]),
        _errorText(context, _error),
        const SizedBox(height: 10),
        if (services.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text('You have not added a service yet. Start from the list: prices and choices are ready for you to change.', textAlign: TextAlign.center, style: KLType.body(c.inkSecondary)),
          )
        else
          for (final s in services)
            _ServiceCard(
              api: widget.api,
              service: s,
              onOpen: () => _edit(service: s),
              footer: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  ?_statusChip(context, s),
                  ?_discountChip(context, s),
                  _SmallAction(icon: Icons.edit_outlined, label: 'Edit', onTap: () => _edit(service: s)),
                  if (nbMap(s['review'])['status'] != 'paused')
                    _SmallAction(
                      icon: s['status'] == 'active' ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      label: s['status'] == 'active' ? 'Pause' : s['status'] == 'draft' ? 'Publish' : 'Turn on',
                      onTap: () => _act(() => widget.api.updateService(nbStr(s['id']), {'status': s['status'] == 'active' ? 'paused' : 'active'})),
                    ),
                  _SmallAction(
                    icon: Icons.delete_outline_rounded,
                    label: 'Remove',
                    danger: true,
                    onTap: () async {
                      if (!await nbConfirm(context, tr('Remove this service? Bookings already made stay.'), yes: 'Remove')) return;
                      await _act(() => widget.api.deleteService(nbStr(s['id'])));
                    },
                  ),
                ]),
              ),
            ),
      ]),
    );
  }
}

/// The menu as a whole: on or off, its name, the break kept after each booking, and the team.
class _MenuSettings extends StatefulWidget {
  const _MenuSettings({super.key, required this.api, required this.menu, required this.settings, required this.onSaved});
  final NeighbourApi api;
  final Json menu;
  final Json settings;
  final VoidCallback onSaved;

  @override
  State<_MenuSettings> createState() => _MenuSettingsState();
}

class _MenuSettingsState extends State<_MenuSettings> {
  bool _open = false;
  late final _title = TextEditingController(text: nbStr(widget.menu['title']));
  late int _buffer = nbInt(widget.menu['buffer_minutes']);
  late List<Json> _team = [for (final t in nbList(widget.menu['team'])) {...t, '_k': _teamKey()}];
  bool _busy = false;
  String _error = '';

  static int _keys = 0;
  static String _teamKey() => 't${++_keys}';

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save(Json patch) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final data = await widget.api.updateServiceMenu(patch);
      if (!mounted) return;
      setState(() => _team = [for (final t in nbList(nbMap(data['menu'])['team'])) {...t, '_k': _teamKey()}]);
      widget.onSaved();
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final published = widget.menu['published'] == true;
    final teams = widget.settings['teams'] != false;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(nbStr(widget.menu['title']).isNotEmpty ? nbStr(widget.menu['title']) : 'My service menu', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
              Text(published ? 'Customers can see and book your services.' : 'Hidden: customers cannot see your services.', style: KLType.caption(c.inkSecondary)),
            ]),
          ),
          Text(published ? 'On' : 'Off', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.ink)),
          Switch(value: published, onChanged: _busy ? null : (on) => _save({'published': on})),
        ]),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: () => setState(() => _open = !_open), child: Text(_open ? 'Close' : 'Name, break between bookings and team')),
        ),
        if (_open) ...[
          TextField(controller: _title, maxLength: 60, decoration: InputDecoration(labelText: tr('Business name (optional)'), hintText: tr('e.g. Kimironko Cuts'), counterText: '')),
          const SizedBox(height: 10),
          DropdownButtonFormField<int>(
            initialValue: _buffer,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Break after each booking')),
            items: [for (final m in ({0, 5, 10, 15, 20, 30, 45, 60, _buffer}.toList()..sort())) DropdownMenuItem(value: m, child: Text(m == 0 ? 'No break' : _durationText(m)))],
            onChanged: (m) => setState(() => _buffer = m ?? _buffer),
          ),
          if (teams) ...[
            const SizedBox(height: 12),
            Text('Team (optional)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
            Text('With a team, customers can choose who serves them and two people can be booked at the same time.', style: TextStyle(fontSize: 11, color: c.inkTertiary)),
            for (final (i, t) in _team.indexed)
              Row(key: ValueKey(t['_k']), children: [
                Expanded(
                  child: TextFormField(
                    initialValue: nbStr(t['name']),
                    inputFormatters: [LengthLimitingTextInputFormatter(40)],
                    decoration: InputDecoration(labelText: tr('Team member'), isDense: true),
                    onChanged: (v) => _team[i] = {..._team[i], 'name': v},
                  ),
                ),
                Checkbox(value: t['active'] != false, onChanged: (on) => setState(() => _team[i] = {..._team[i], 'active': on == true})),
                Text('Working', style: KLType.caption(c.inkSecondary)),
                IconButton(
                  tooltip: tr('Remove from the team'),
                  onPressed: () => setState(() => _team.removeAt(i)),
                  icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                ),
              ]),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _team.add({'name': '', 'active': true, '_k': _teamKey()})),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Add someone'),
              ),
            ),
          ],
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _save({
                      'title': _title.text.trim(),
                      'buffer_minutes': _buffer,
                      if (teams)
                        'team': [
                          for (final t in _team)
                            if (nbStr(t['name']).trim().isNotEmpty) {for (final e in t.entries) if (e.key != '_k') e.key: e.value},
                        ],
                    }),
            child: Text(_busy ? 'Saving…' : 'Save'),
          ),
        ],
        _errorText(context, _error),
      ]),
    );
  }
}

/// The default services of each category, ready to be added and changed. Pops with the template picked.
class _TemplatePicker extends StatefulWidget {
  const _TemplatePicker({required this.api});
  final NeighbourApi api;

  @override
  State<_TemplatePicker> createState() => _TemplatePickerState();
}

class _TemplatePickerState extends State<_TemplatePicker> {
  List<Json> _categories = [];
  String _category = '';
  List<Json>? _templates;
  final List<String> _picked = [];
  String _error = '';

  void _toggle(String id) => setState(() => _picked.contains(id) ? _picked.remove(id) : _picked.add(id));

  void _add() {
    final chosen = [for (final t in _templates ?? <Json>[]) if (_picked.contains(nbStr(t['id']))) t];
    if (chosen.isEmpty) return;
    final name = nbStr(_categories.where((cat) => nbStr(cat['key']) == _category).firstOrNull?['name']);
    Navigator.of(context).pop(chosen.length == 1 ? chosen.first : {'combined': true, 'templates': chosen, 'category_name': name});
  }

  @override
  void initState() {
    super.initState();
    widget.api.serviceCategories().then((d) {
      if (!mounted) return;
      setState(() => _categories = nbList(d['categories']));
      if (_categories.isNotEmpty) _pick(nbStr(_categories.first['key']));
    }).catchError((Object e) {
      if (mounted) setState(() => _error = nbError(e));
    });
  }

  Future<void> _pick(String key) async {
    setState(() {
      _category = key;
      _templates = null;
      _picked.clear();
      _error = '';
    });
    try {
      final data = await widget.api.serviceTemplates(category: key);
      if (mounted && _category == key) setState(() => _templates = nbList(data['templates']));
    } catch (e) {
      if (mounted && _category == key) setState(() => _error = nbError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final chosen = [for (final t in _templates ?? <Json>[]) if (_picked.contains(nbStr(t['id']))) t];
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(title: const Text('Add from the list')),
      bottomNavigationBar: chosen.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Row(children: [
                  TextButton(onPressed: () => setState(_picked.clear), child: const Text('Clear')),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('templates-add'),
                      onPressed: _add,
                      child: Text(chosen.length == 1 ? '${tr('Add')} ${nbStr(chosen.first['name'])}' : 'Add ${chosen.length} as one service'),
                    ),
                  ),
                ]),
              ),
            ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Text('Tick the services you offer. Several become one service, and customers choose between them.', style: KLType.caption(c.inkSecondary)),
        const SizedBox(height: 8),
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final cat in _categories)
              Padding(padding: const EdgeInsets.only(right: 6), child: NbChip(label: nbStr(cat['name']), selected: _category == nbStr(cat['key']), onTap: () => _pick(nbStr(cat['key'])))),
          ]),
        ),
        const SizedBox(height: 10),
        if (_error.isNotEmpty)
          Text(_error, style: KLType.body(c.danger))
        else if (_templates == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else
          for (final t in _templates!)
            Builder(builder: (context) {
              final on = _picked.contains(nbStr(t['id']));
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? c.primary : c.line, width: on ? 1.5 : 1)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _toggle(nbStr(t['id'])),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(nbStr(t['name']), style: TextStyle(fontWeight: FontWeight.w700, color: c.ink)),
                          Text('${tr(smModelLabel[nbStr(nbMap(t['pricing'])['model'])] ?? '')} · ${_durationText(nbInt(t['duration_minutes']))}', style: KLType.caption(c.inkSecondary)),
                          const SizedBox(height: 4),
                          Text(nbStr(t['price_label']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.primary)),
                        ]),
                      ),
                      Icon(on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: on ? c.primary : c.inkTertiary),
                    ]),
                  ),
                ),
              );
            }),
      ]),
    );
  }
}

class _SmallAction extends StatelessWidget {
  const _SmallAction({required this.icon, required this.label, required this.onTap, this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final fg = danger ? c.danger : c.inkSecondary;
    return Material(
      color: c.fill,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
          ]),
        ),
      ),
    );
  }
}

/// One service: from a template, an existing one or the provider's own. Name,
/// price and place first; photo, hours, who does it and the description under
/// "More details" (the website's ServiceForm).
class _ServiceForm extends StatefulWidget {
  const _ServiceForm({required this.api, this.service, this.template, this.templates, this.categoryName = '', this.team = const [], this.settings = const {}});
  final NeighbourApi api;
  final Json? service;
  final Json? template;
  /// Several services from the list, offered as one (their types).
  final List<Json>? templates;
  final String categoryName;
  final List<Json> team;
  final Json settings;

  @override
  State<_ServiceForm> createState() => _ServiceFormState();
}

class _ServiceFormState extends State<_ServiceForm> {
  List<Json> _categories = [];
  Json _otherWords = smFormWordsDefault;
  late final Json? _combo = (widget.templates?.length ?? 0) > 1 ? smCombineTemplates(widget.templates!, widget.categoryName) : null;
  Json? get _fromList => widget.template ?? _combo;
  Json? get _start => widget.service ?? _fromList;
  late String _category = nbStr(widget.service?['category']).isNotEmpty
      ? nbStr(widget.service!['category'])
      : nbStr(_fromList?['category']).isNotEmpty
          ? nbStr(_fromList!['category'])
          : 'barbershop';
  late final _categoryName = TextEditingController(text: nbStr(widget.service?['category_name']));
  late final _name = TextEditingController(text: nbStr(_start?['name']));
  late Json _config = smConfigOf(_start ?? const {});
  // The simple form (types, extras, time and price) unless the service is priced another way (per kg, package, quotation…).
  late bool _advanced = !smIsSimpleConfig(_config);
  final _area = TextEditingController();
  late final _address = TextEditingController(text: nbStr(nbMap(widget.service?['location'])['label']));
  late double? _lat = _num(nbMap(widget.service?['location'])['lat']);
  late double? _lng = _num(nbMap(widget.service?['location'])['lng']);
  late final _description = TextEditingController(text: nbStr(_start?['description']));
  late Set<int> _days = widget.service == null ? {1, 2, 3, 4, 5, 6} : {for (final h in nbList(widget.service!['hours'])) nbInt(h['day'])};
  late String _open = _firstHours('open', '08:00');
  late String _close = _firstHours('close', '18:00');
  late Set<String> _who = {for (final id in (widget.service?['team_member_ids'] as List? ?? const [])) '$id'};
  // The discount (the website's form): a percentage or an amount, optional days.
  late final Json _savedDiscount = nbMap(widget.service?['discount']);
  late String _discKind = nbStr(_savedDiscount['kind']);
  late final _discValue = TextEditingController(text: nbInt(_savedDiscount['value']) > 0 ? '${nbInt(_savedDiscount['value'])}' : '');
  late final _discLabel = TextEditingController(text: nbStr(_savedDiscount['label']));
  late String _discFrom = nbStr(_savedDiscount['starts_on']);
  late String _discUntil = nbStr(_savedDiscount['ends_on']);
  NbFile? _photo;
  bool _more = false;
  bool _busy = false;
  bool _locating = false;
  String _error = '';

  static double? _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

  String _firstHours(String key, String fallback) {
    final hours = nbList(widget.service?['hours']);
    return hours.isEmpty ? fallback : nbStr(hours.first[key]);
  }

  bool get _isDraft => widget.service == null || widget.service!['status'] == 'draft';

  @override
  void initState() {
    super.initState();
    widget.api.serviceCategories().then((d) {
      if (mounted) {
        setState(() {
          _categories = nbList(d['categories']);
          _otherWords = smFormWords(d['other_form_words']);
        });
      }
    }).catchError((_) {});
  }

  @override
  void dispose() {
    for (final c in [_categoryName, _name, _area, _address, _description, _discValue, _discLabel]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _here() async {
    setState(() => _locating = true);
    final p = await gps.currentPosition();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (p != null) {
        _lat = p.lat;
        _lng = p.lng;
      }
    });
    nbSnack(context, p == null ? 'Could not get your location. Allow location access and try again.' : 'Your location is saved with the service.');
  }

  Future<void> _pickTime(bool opening) async {
    final current = (opening ? _open : _close).split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.tryParse(current.first) ?? 8, minute: int.tryParse(current.last) ?? 0),
    );
    if (picked == null) return;
    final text = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() => opening ? _open = text : _close = text);
  }

  Future<void> _pickDay(bool from) async {
    final current = DateTime.tryParse(from ? _discFrom : _discUntil);
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? today,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 3),
    );
    if (picked == null) return;
    final text = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    setState(() => from ? _discFrom = text : _discUntil = text);
  }

  Future<void> _pickPhoto() async {
    final file = await nbPickFile(context, allowPdf: false);
    if (file == null || !mounted) return;
    if (file.isVideo) {
      setState(() => _error = tr('Choose a photo (JPEG, PNG or WebP).'));
      return;
    }
    setState(() => _photo = file);
  }

  Future<void> _save(String? status) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    final label = [_address.text.trim(), _area.text.trim()].where((s) => s.isNotEmpty).join(', ');
    final body = <String, dynamic>{
      'name': _name.text.trim(),
      ...smConfigBody(_config),
      'description': _description.text.trim(),
      'hours': [for (final d in (_days.toList()..sort())) {'day': d, 'open': _open, 'close': _close}],
      if (widget.team.isNotEmpty) 'team_member_ids': _who.toList(),
      'status': ?status,
      // Sent when set, or null to end one the service had. Never for a quotation.
      if (nbStr(nbMap(_config['pricing'])['model']) != 'QUOTATION' && (_discKind.isNotEmpty || _savedDiscount.isNotEmpty))
        'discount': _discKind.isEmpty
            ? null
            : {'kind': _discKind, 'value': int.tryParse(_discValue.text) ?? 0, 'starts_on': _discFrom.isEmpty ? null : _discFrom, 'ends_on': _discUntil.isEmpty ? null : _discUntil, 'label': _discLabel.text.trim()},
      if (label.isNotEmpty) 'location': {'label': label, 'lat': _lat, 'lng': _lng},
    };
    try {
      final service = widget.service;
      final template = widget.template;
      final Json saved;
      if (template != null) {
        saved = await widget.api.addServiceTemplate({'template_id': template['id'], ...body});
      } else if (_combo != null) {
        saved = await widget.api.addServiceTemplate({'template_ids': [for (final t in widget.templates!) t['id']], ...body});
      } else {
        final own = {...body, 'category': _category, if (_category == 'other') 'category_name': _categoryName.text.trim()};
        saved = service == null ? await widget.api.createService(own) : await widget.api.updateService(nbStr(service['id']), own);
      }
      final photo = _photo;
      final id = nbStr(nbMap(saved['service'])['id']);
      if (photo != null && id.isNotEmpty) await widget.api.setServiceImage(id, photo.name, photo.bytes);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The examples in the form are the category's (car wash: "e.g. Saloon car, SUV").
  Json get _words {
    final words = _category == 'other' ? _otherWords : smFormWords(_categories.where((cat) => nbStr(cat['key']) == _category).firstOrNull?['form_words']);
    // Services offered as one (several from the list): their types are services, not e.g. vehicle types.
    final group = nbList(_config['option_groups']).firstOrNull;
    if (nbMap(_config['pricing'])['model'] == 'VARIANT' && group?['name'] == 'Service') {
      return {...words, 'types': 'services', 'type_group': 'Service', 'type_name': words['service_name']};
    }
    return words;
  }

  Future<void> _useSimple() async {
    if (!smIsSimpleConfig(_config) && !await nbConfirm(context, tr('The simple form keeps the price, the types and the extras. The rest of this pricing is removed. Continue?'), yes: 'Continue')) return;
    if (!mounted) return;
    setState(() {
      _config = smToSimpleConfig(_config, _words);
      _advanced = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final template = widget.template;
    final service = widget.service;
    final models = [
      for (final m in (_categories.where((cat) => nbStr(cat['key']) == _category).firstOrNull?['pricing_models'] as List? ?? const [])) '$m',
    ];
    final words = _words;
    final simpleAllowed = models.isEmpty || (models.contains('FIXED') && models.contains('VARIANT'));
    final showAdvanced = _advanced || !simpleAllowed;
    final hoursText = _hours([for (final d in _days) {'day': d, 'open': _open, 'close': _close}]);
    final imageUrl = widget.api.media(nbStr(service?['image_url']));
    final choosable = _categories.where((cat) => cat['allow_custom'] != false || nbStr(cat['key']) == _category).toList();
    final discountsOpen = widget.settings['discounts'] != false;
    // Not for a quotation, nor while KitchenLink has discounts off (one already saved can still be removed).
    final canDiscount = nbStr(nbMap(_config['pricing'])['model']) != 'QUOTATION' && (discountsOpen || _savedDiscount.isNotEmpty);
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(title: Text(service != null ? tr('Edit service') : template != null ? '${tr('Add')} ${nbStr(template['name'])}' : _combo != null ? tr('Add ${widget.templates!.length} services as one') : tr('Add your own service'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_fromList == null && nbStr(service?['template_key']).isEmpty) ...[
          DropdownButtonFormField<String>(
            initialValue: _category,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Category')),
            items: [
              for (final cat in choosable) DropdownMenuItem(value: nbStr(cat['key']), child: Text(nbStr(cat['name']))),
              if (!choosable.any((cat) => nbStr(cat['key']) == _category) && _category != 'other') DropdownMenuItem(value: _category, child: Text(_category)),
              const DropdownMenuItem(value: 'other', child: Text('Something else (add your own)')),
            ],
            onChanged: (v) => setState(() => _category = v ?? _category),
          ),
          const SizedBox(height: 12),
        ],
        if (_category == 'other' && _fromList == null) ...[
          TextField(controller: _categoryName, maxLength: 40, decoration: InputDecoration(labelText: tr('Your category'), hintText: tr('e.g. Tailoring, Plumbing'))),
          const SizedBox(height: 4),
        ],
        TextField(controller: _name, maxLength: 60, decoration: InputDecoration(labelText: tr('Service name'), hintText: tr(nbStr(words['service_name'])), counterText: '')),
        const SizedBox(height: 12),
        if (showAdvanced) ...[
          ServiceConfigEditor(value: _config, onChanged: (v) => setState(() => _config = v), models: models.isEmpty ? null : models),
          if (simpleAllowed) Align(alignment: Alignment.centerLeft, child: TextButton(key: const ValueKey('use-simple-form'), onPressed: _useSimple, child: const Text('Use the simple form'))),
        ] else
          SimpleServiceEditor(value: _config, onChanged: (v) => setState(() => _config = v), words: words),
        const SizedBox(height: 16),
        Text('${tr('Where you offer it')}${_fromList != null ? ' ${tr('(empty: where your other services are)')}' : ''}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
        const SizedBox(height: 6),
        TextField(controller: _area, maxLength: 60, decoration: InputDecoration(labelText: tr('Area'), counterText: '')),
        const SizedBox(height: 10),
        TextField(controller: _address, maxLength: 120, decoration: InputDecoration(labelText: tr('Street or place'), counterText: '')),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _locating ? null : _here,
            icon: Icon(_lat != null ? Icons.check_circle_outline_rounded : Icons.my_location_rounded, size: 18),
            label: Text(_locating ? 'Finding you…' : _lat != null ? 'Location saved. Update it' : 'Use where I am now'),
          ),
        ),
        Text('At your place of work now? Tap “Use where I am now”. Otherwise, type your area and street.', style: TextStyle(fontSize: 11, color: c.inkTertiary)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: () => setState(() => _more = !_more), child: Text(_more ? 'Fewer details' : 'More details')),
        ),
        if (_more) ...[
          if (!showAdvanced) ...[
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('price-another-way'),
                borderRadius: BorderRadius.circular(16),
                onTap: () => setState(() => _advanced = true),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Price it another way', style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
                    Text('Per kg or item, a package, a quotation, questions before booking, a minimum charge', style: TextStyle(fontSize: 11, color: c.inkTertiary)),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text('Photo (optional)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
          const SizedBox(height: 6),
          Row(children: [
            if (_photo != null)
              ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(_photo!.bytes, width: 72, height: 72, fit: BoxFit.cover))
            else if (imageUrl != null && imageUrl.isNotEmpty)
              ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.network(imageUrl, width: 72, height: 72, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox(width: 72, height: 72))),
            const SizedBox(width: 10),
            OutlinedButton.icon(onPressed: _pickPhoto, icon: const Icon(Icons.photo_outlined, size: 18), label: Text(_photo != null || (imageUrl ?? '').isNotEmpty ? 'Change the photo' : 'Add a photo')),
          ]),
          const SizedBox(height: 12),
          Text('Days you work', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var d = 0; d < 7; d++)
              FilterChip(
                label: Text(_dayNames[d]),
                selected: _days.contains(d),
                showCheckmark: false,
                selectedColor: c.primary,
                labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _days.contains(d) ? c.onPrimary : c.inkSecondary),
                onSelected: (on) => setState(() => _days = on ? {..._days, d} : (_days.toSet()..remove(d))),
              ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => _pickTime(true), child: Text('${tr('Opens')} $_open'))),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton(onPressed: () => _pickTime(false), child: Text('${tr('Closes')} $_close'))),
          ]),
          if (widget.team.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Who does it (none ticked: anyone on the team)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in widget.team)
                FilterChip(
                  label: Text(nbStr(t['name'])),
                  selected: _who.contains(nbStr(t['id'])),
                  showCheckmark: false,
                  selectedColor: c.primary,
                  labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _who.contains(nbStr(t['id'])) ? c.onPrimary : c.inkSecondary),
                  onSelected: (on) => setState(() => _who = on ? {..._who, nbStr(t['id'])} : (_who.toSet()..remove(nbStr(t['id'])))),
                ),
            ]),
          ],
          const SizedBox(height: 12),
          TextField(controller: _description, maxLines: 2, maxLength: 300, decoration: InputDecoration(labelText: tr('Description (optional)'), hintText: tr(nbStr(words['description'])))),
          if (canDiscount) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: const ValueKey('discount-kind'),
              initialValue: _discKind,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Discount (optional)')),
              items: [
                const DropdownMenuItem(value: '', child: Text('No discount')),
                if (discountsOpen || _discKind == 'percent') const DropdownMenuItem(value: 'percent', child: Text('A percentage off')),
                if (discountsOpen || _discKind == 'amount') const DropdownMenuItem(value: 'amount', child: Text('An amount off (RWF)')),
              ],
              onChanged: (v) => setState(() => _discKind = v ?? ''),
            ),
            if (_discKind.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('discount-value'),
                    controller: _discValue,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
                    decoration: InputDecoration(labelText: tr(_discKind == 'percent' ? 'Percent off' : 'RWF off'), hintText: _discKind == 'percent' ? '1-90' : tr('e.g. 500')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const ValueKey('discount-label'),
                    controller: _discLabel,
                    inputFormatters: [LengthLimitingTextInputFormatter(40)],
                    decoration: InputDecoration(labelText: tr('Shown to customers (optional)'), hintText: tr('e.g. Holiday price')),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => _pickDay(true), child: Text(_discFrom.isEmpty ? tr('From (optional)') : '${tr('From')} ${_discFrom.split('-').reversed.join('/')}'))),
                if (_discFrom.isNotEmpty) IconButton(tooltip: tr('Clear'), onPressed: () => setState(() => _discFrom = ''), icon: const Icon(Icons.close_rounded, size: 18)),
                const SizedBox(width: 6),
                Expanded(child: OutlinedButton(onPressed: () => _pickDay(false), child: Text(_discUntil.isEmpty ? tr('Until (optional)') : '${tr('Until')} ${_discUntil.split('-').reversed.join('/')}'))),
                if (_discUntil.isNotEmpty) IconButton(tooltip: tr('Clear'), onPressed: () => setState(() => _discUntil = ''), icon: const Icon(Icons.close_rounded, size: 18)),
              ]),
              const SizedBox(height: 6),
              Text('KitchenLink takes it off the price; customers see the old price crossed out. Bookings already made keep their price.', style: TextStyle(fontSize: 11, color: c.inkTertiary)),
            ],
          ],
        ] else
          Text('${tr('Open')} $hoursText. ${tr(canDiscount ? 'Photo, hours, who does it and a discount are under More details.' : 'Photo, hours and who does it are under More details.')}', style: TextStyle(fontSize: 11, color: c.inkTertiary)),
        _errorText(context, _error),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: _isDraft
                ? OutlinedButton(onPressed: _busy ? null : () => _save('draft'), child: const Text('Save as draft'))
                : OutlinedButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          ),
          const SizedBox(width: 10),
          Expanded(child: FilledButton(onPressed: _busy ? null : () => _save(_isDraft ? 'active' : null), child: Text(_busy ? 'Saving…' : _isDraft ? 'Publish' : 'Save'))),
        ]),
        if (widget.settings['custom_services'] == false && _fromList == null && service == null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Adding your own services is closed right now: add from the list.', style: TextStyle(fontSize: 11, color: c.warning)),
          ),
      ]),
    );
  }
}
