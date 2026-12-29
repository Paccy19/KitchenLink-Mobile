import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart' show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart' show Json;
import '../design/tokens.dart';
import '../i18n/kl_text.dart';
import '../i18n/language.dart';
import 'neighbour_ui.dart';

/// NEARBY SERVICES menus: the pieces shared by the customer's booking sheet,
/// the provider's menu and the admin catalogue (the website's
/// `src/components/neighbour/ServiceMenuParts.jsx`). Everything is drawn from
/// the service's own configuration (pricing model, choices, extras, counted
/// items, questions); the price shown always comes from the server's
/// `POST /neighbour/services/:id/price`, never from here.

String smRwf(Object? n) {
  final value = nbInt(n);
  final text = value.abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return 'RWF ${value < 0 ? '-' : ''}$text';
}

/// A discount line's amount: "− RWF 1,600" (the server sends it negative).
String smDiscountAmount(Object? n) => '− ${smRwf(nbInt(n).abs())}';

/// Prices also in another currency (display only: everything is paid in RWF).
/// KitchenLink turns currencies on; the server writes each "≈" text
/// (`price_equivalents`, `total_equivalents`); the customer's choice is kept
/// on the phone (`kl_service_currency`, like the website's localStorage key).
class ShownCurrency extends ValueNotifier<String> {
  ShownCurrency._() : super('');

  static final instance = ShownCurrency._();
  static const _key = 'kl_service_currency';
  static const _storage = FlutterSecureStorage();
  static bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final saved = await _storage.read(key: _key);
      if (saved != null && RegExp(r'^[A-Z]{3}$').hasMatch(saved)) value = saved;
    } catch (_) {}
  }

  Future<void> set(String code) async {
    value = code;
    try {
      if (code.isEmpty) {
        await _storage.delete(key: _key);
      } else {
        await _storage.write(key: _key, value: code);
      }
    } catch (_) {}
  }
}

/// The server's "≈" text for the chosen currency, when there is one.
class ServiceEquivalent extends StatelessWidget {
  const ServiceEquivalent({super.key, required this.equivalents, this.fontSize = 11, this.textAlign});
  final Object? equivalents;
  final double fontSize;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return ValueListenableBuilder<String>(
      valueListenable: ShownCurrency.instance,
      builder: (context, code, _) {
        final text = code.isEmpty ? '' : nbStr(nbMap(equivalents)[code]);
        if (text.isEmpty) return const SizedBox.shrink();
        return Text(text, textAlign: textAlign, style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600, color: c.inkTertiary));
      },
    );
  }
}

/// "Also show prices in": only when KitchenLink turned on other currencies.
class ServiceCurrencyPicker extends StatefulWidget {
  const ServiceCurrencyPicker({super.key, required this.currencies});
  final List<Json> currencies;

  @override
  State<ServiceCurrencyPicker> createState() => _ServiceCurrencyPickerState();
}

class _ServiceCurrencyPickerState extends State<ServiceCurrencyPicker> {
  @override
  void initState() {
    super.initState();
    ShownCurrency.instance.load();
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    if (widget.currencies.isEmpty) return const SizedBox.shrink();
    return ValueListenableBuilder<String>(
      valueListenable: ShownCurrency.instance,
      builder: (context, code, _) {
        final chosen = widget.currencies.where((x) => nbStr(x['code']) == code).firstOrNull;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Also show prices in', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
            DropdownButton<String>(
              key: const ValueKey('service-currency'),
              value: chosen == null ? '' : code,
              isDense: true,
              underline: const SizedBox.shrink(),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.ink),
              items: [
                DropdownMenuItem(value: '', child: Text('RWF only')),
                for (final x in widget.currencies)
                  DropdownMenuItem(value: nbStr(x['code']), child: Text('${nbStr(x['code'])} · ${nbStr(x['name'])}')),
              ],
              onChanged: (v) => ShownCurrency.instance.set(v ?? ''),
            ),
            if (chosen != null)
              Text('${nbStr(chosen['rate_label'])}. You always pay in RWF.', style: TextStyle(fontSize: 11, color: c.inkTertiary)),
          ]),
        );
      },
    );
  }
}

/// A service's price as customers see it: the price, the regular price
/// crossed out while a discount runs, and the discount's badge. The server
/// works out all three.
class ServicePriceTag extends StatelessWidget {
  const ServicePriceTag({super.key, required this.service, this.fontSize = 12});
  final Json service;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final s = service;
    final price = nbStr(s['price_label']).isNotEmpty ? nbStr(s['price_label']) : smRwf(s['price_rwf']);
    final regular = nbStr(s['regular_price_label']);
    final badge = s['discount_active'] == true ? nbStr(s['discount_label']) : '';
    return Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (regular.isNotEmpty)
        Text(regular, style: TextStyle(fontSize: fontSize - 1, fontWeight: FontWeight.w600, color: c.inkTertiary, decoration: TextDecoration.lineThrough)),
      Text(price, style: TextStyle(fontSize: fontSize, fontWeight: fontSize > 14 ? FontWeight.w900 : FontWeight.w800, color: c.primary)),
      if (badge.isNotEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(color: c.successSoft, borderRadius: BorderRadius.circular(20)),
          child: Text(badge, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c.success)),
        ),
      ServiceEquivalent(equivalents: s['price_equivalents'], fontSize: fontSize > 14 ? 12 : 11),
    ]);
  }
}

String smDuration(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m > 0 ? '$h h $m min' : '$h h';
}

String _plus(int n) => n > 0 ? ' +${smRwf(n)}' : '';

const smModelLabel = {
  'FIXED': 'One fixed price',
  'VARIANT': 'Price depends on choices',
  'PER_UNIT': 'Price per kg, item, room…',
  'DURATION': 'Price depends on how long',
  'PACKAGE': 'A package',
  'STARTING_FROM': 'Starting price, extras added',
  'QUOTATION': 'I send a quotation',
};

List<String> _ids(Object? v) => v is List ? v.map((e) => '$e').toList() : (v == null || '$v'.isEmpty ? <String>[] : ['$v']);

/// The groups shown for what is chosen so far (a choice may depend on another).
List<Json> smVisibleGroups(Json service, Json options) => nbList(service['option_groups']).where((g) {
      final showIf = nbMap(g['show_if']);
      if (nbStr(showIf['group_id']).isEmpty) return true;
      final picked = _ids(options[nbStr(showIf['group_id'])]);
      final allowed = _ids(showIf['option_ids']);
      return picked.any(allowed.contains);
    }).toList();

class SmStepper extends StatelessWidget {
  const SmStepper({super.key, required this.value, required this.onChanged, required this.label, this.min = 0, this.max = 99});
  final int value;
  final int min;
  final int max;
  final String label;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return Container(
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: '${tr('Fewer:')} $label',
          visualDensity: VisualDensity.compact,
          onPressed: value <= min ? null : () => onChanged(value - 1 < min ? min : value - 1),
          icon: const Icon(Icons.remove_rounded, size: 18),
        ),
        SizedBox(width: 28, child: Text('$value', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, color: c.ink))),
        IconButton(
          tooltip: '${tr('More:')} $label',
          visualDensity: VisualDensity.compact,
          onPressed: value >= max ? null : () => onChanged(value + 1 > max ? max : value + 1),
          icon: const Icon(Icons.add_rounded, size: 18),
        ),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.selected, required this.onTap, required this.child, this.radio = true});
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final bool radio;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return Semantics(
      selected: selected,
      checked: radio ? null : selected,
      inMutuallyExclusiveGroup: radio,
      button: true,
      child: Material(
        color: selected ? c.primary : c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? c.primary : c.line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: DefaultTextStyle.merge(style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: selected ? c.onPrimary : c.ink), child: child),
          ),
        ),
      ),
    );
  }
}

Widget _label(BuildContext context, String text) =>
    Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: nbColors(context).inkSecondary)));

/// What the customer chooses for one service. [value] is a selection
/// ({ options, add_ons, quantity, quantities, duration_id, answers }).
class ServiceChoices extends StatelessWidget {
  const ServiceChoices({super.key, required this.service, required this.value, required this.onChanged});
  final Json service;
  final Json value;
  final ValueChanged<Json> onChanged;

  void _set(Json patch) => onChanged({...value, ...patch});

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final pricing = nbMap(service['pricing']);
    final model = nbStr(pricing['model']).isEmpty ? 'FIXED' : nbStr(pricing['model']);
    final options = nbMap(value['options']);
    final addOns = nbMap(value['add_ons']);
    final quantities = nbMap(value['quantities']);
    final answers = nbMap(value['answers']);
    final unit = nbStr(pricing['unit_label']).isNotEmpty ? nbStr(pricing['unit_label']) : nbStr(pricing['unit']);
    final includes = (pricing['includes'] as List? ?? const []).map((e) => '$e').toList();
    final children = <Widget>[];

    if (model == 'PACKAGE' && includes.isNotEmpty) {
      children.add(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label(context, 'The package includes'),
        for (final x in includes) Text('•  $x', style: KLType.body(c.ink)),
      ]));
    }
    if (model == 'DURATION') {
      children.add(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _label(context, 'How long'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final d in nbList(pricing['durations']))
            _Chip(
              selected: value['duration_id'] == d['id'],
              onTap: () => _set({'duration_id': d['id']}),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(smDuration(nbInt(d['minutes']))), Text(smRwf(d['price_rwf']), style: const TextStyle(fontWeight: FontWeight.w600))]),
            ),
        ]),
      ]));
    }
    if (model == 'PER_UNIT') {
      final min = nbInt(pricing['min_quantity']) == 0 ? 1 : nbInt(pricing['min_quantity']);
      children.add(Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${tr('How many')} $unit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
            Text('${smRwf(pricing['price_rwf'])} ${tr('per')} $unit', style: KLType.caption(c.inkTertiary)),
          ]),
        ),
        SmStepper(
          label: unit,
          value: value['quantity'] == null ? min : nbInt(value['quantity']),
          min: min,
          max: nbInt(pricing['max_quantity']) == 0 ? 100 : nbInt(pricing['max_quantity']),
          onChanged: (n) => _set({'quantity': n}),
        ),
      ]));
    }
    for (final g in smVisibleGroups(service, options)) {
      final multiple = g['kind'] == 'multiple';
      final required = g['required'] == true;
      final min = nbInt(g['min']);
      final hint = required ? (multiple && min > 1 ? '(${tr('choose at least')} $min)' : tr('(choose one)')) : tr('(optional)');
      final picked = _ids(options[nbStr(g['id'])]);
      final groupOptions = nbList(g['options']);
      children.add(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: nbStr(g['name'])),
            TextSpan(text: ' $hint', style: TextStyle(fontWeight: FontWeight.w400, color: c.inkTertiary)),
          ]), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
        ),
        for (final o in groupOptions)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _Chip(
              radio: !multiple,
              selected: picked.contains(nbStr(o['id'])),
              onTap: () {
                final next = {...options};
                final id = nbStr(o['id']);
                if (multiple) {
                  final now = picked.toSet();
                  final max = nbInt(g['max']) == 0 ? groupOptions.length : nbInt(g['max']);
                  if (now.contains(id)) {
                    now.remove(id);
                  } else if (now.length < max) {
                    now.add(id);
                  }
                  next[nbStr(g['id'])] = now.toList();
                } else {
                  next[nbStr(g['id'])] = picked.contains(id) && !required ? null : id;
                }
                _set({'options': next});
              },
              child: Row(children: [
                Expanded(child: Text(nbStr(o['name']))),
                if (nbInt(o['price_rwf']) != 0)
                  Text(model == 'VARIANT' && nbInt(pricing['price_rwf']) == 0 ? smRwf(o['price_rwf']) : _plus(nbInt(o['price_rwf'])), style: const TextStyle(fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
      ]));
    }
    for (final q in nbList(service['quantities'])) {
      final id = nbStr(q['id']);
      children.add(Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(nbStr(q['name']), style: TextStyle(fontWeight: FontWeight.w700, color: c.ink)),
            Text('${smRwf(q['price_rwf'])} ${tr('each')}${nbInt(q['included']) > 0 ? ', ${nbInt(q['included'])} ${tr('included')}' : ''}', style: KLType.caption(c.inkTertiary)),
          ]),
        ),
        SmStepper(
          label: nbStr(q['name']),
          value: quantities[id] == null ? nbInt(q['min']) : nbInt(quantities[id]),
          min: nbInt(q['min']),
          max: nbInt(q['max']) == 0 ? 50 : nbInt(q['max']),
          onChanged: (n) => _set({'quantities': {...quantities, id: n}}),
        ),
      ]));
    }
    final extras = nbList(service['add_ons']);
    if (extras.isNotEmpty) {
      children.add(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _label(context, 'Extras (optional)'),
        for (final a in extras)
          Builder(builder: (context) {
            final id = nbStr(a['id']);
            final qty = nbInt(addOns[id]);
            final maxQty = nbInt(a['max_quantity']) == 0 ? 1 : nbInt(a['max_quantity']);
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
              child: Row(children: [
                Expanded(
                  child: CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: qty > 0,
                    onChanged: (on) => _set({'add_ons': {...addOns, id: on == true ? 1 : 0}}),
                    title: Text(nbStr(a['name']), style: TextStyle(fontWeight: FontWeight.w700, color: c.ink)),
                    subtitle: Text('${_plus(nbInt(a['price_rwf'])).trim()}${nbInt(a['duration_minutes']) > 0 ? ' · ${smDuration(nbInt(a['duration_minutes']))}' : ''}', style: KLType.caption(c.inkTertiary)),
                  ),
                ),
                if (qty > 0 && maxQty > 1)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: SmStepper(label: nbStr(a['name']), value: qty, min: 1, max: maxQty, onChanged: (n) => _set({'add_ons': {...addOns, id: n}})),
                  ),
              ]),
            );
          }),
      ]));
    }
    for (final r in nbList(service['requirements'])) {
      final id = nbStr(r['id']);
      final title = Text.rich(TextSpan(children: [
        TextSpan(text: nbStr(r['label'])),
        if (r['required'] != true) TextSpan(text: ' ${tr('(optional)')}', style: TextStyle(fontWeight: FontWeight.w400, color: c.inkTertiary)),
      ]), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary));
      void answer(Object? v) => _set({'answers': {...answers, id: v}});
      final kind = nbStr(r['kind']);
      if (kind == 'choice') {
        final choices = (r['choices'] as List? ?? const []).map((e) => '$e').toList();
        children.add(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          title,
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            initialValue: choices.contains(nbStr(answers[id])) ? nbStr(answers[id]) : null,
            isExpanded: true,
            hint: const Text('Choose…'),
            items: [for (final ch in choices) DropdownMenuItem(value: ch, child: Text(ch))],
            onChanged: answer,
          ),
        ]));
      } else if (kind == 'yes_no') {
        children.add(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          title,
          const SizedBox(height: 4),
          Wrap(spacing: 6, children: [
            for (final v in ['yes', 'no']) _Chip(selected: answers[id] == v, onTap: () => answer(v), child: Text(v == 'yes' ? 'Yes' : 'No')),
          ]),
        ]));
      } else {
        children.add(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          title,
          const SizedBox(height: 4),
          TextFormField(
            key: ValueKey('answer-$id'),
            initialValue: nbStr(answers[id]),
            keyboardType: kind == 'number' ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
            inputFormatters: [if (kind == 'number') FilteringTextInputFormatter.allow(RegExp(r'[\d.]')), LengthLimitingTextInputFormatter(kind == 'number' ? 9 : 500)],
            decoration: const InputDecoration(isDense: true),
            onChanged: answer,
          ),
        ]));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, w) in children.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 14), child: w),
    ]);
  }
}

/// The lines of one priced item to show. With one service the base price is
/// the item itself; with several, every item shows its base line too, and its
/// own heading only when the first line does not already carry its name.
({List<Json> lines, bool heading}) smItemLines(Json it, bool many) {
  final lines = nbList(it['lines']).where((l) => nbInt(l['amount_rwf']) > 0 || l['kind'] == 'option' || l['kind'] == 'quantity' || l['kind'] == 'discount' || (many && l['kind'] == 'base')).toList();
  final first = lines.firstOrNull;
  final heading = many && !(first != null && first['kind'] == 'base' && nbInt(first['quantity']) == 1 && nbStr(first['name']) == nbStr(it['name']));
  return (lines: lines, heading: heading);
}

String _lineName(Json l, Json it, bool single) {
  final base = l['kind'] == 'base' && single && nbInt(l['quantity']) == 1 ? nbStr(it['name']) : nbStr(l['name']);
  final qty = nbInt(l['quantity']);
  return '$base${qty > 1 ? ' × $qty${nbStr(l['unit']).isNotEmpty ? ' ${nbStr(l['unit'])}' : ''}' : ''}${nbInt(l['included']) > 0 ? ' (${nbInt(l['included'])} ${tr('included')})' : ''}';
}

/// The server's price for the selection: each line, the total and how firm it is.
class PriceSummary extends StatelessWidget {
  const PriceSummary({super.key, required this.price, this.loading = false});
  final Json? price;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final p = price;
    if (p == null) return loading ? Text('Working out the price…', style: KLType.caption(c.inkTertiary)) : const SizedBox.shrink();
    final items = nbList(p['items']);
    final missing = nbList(p['missing']);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(16)),
      child: Semantics(
        liveRegion: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final it in items) ...[
            if (smItemLines(it, items.length > 1).heading) Text(nbStr(it['name']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.inkSecondary)),
            for (final l in smItemLines(it, items.length > 1).lines)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: l['kind'] == 'discount'
                    ? Row(children: [
                        Expanded(child: Text(nbStr(l['name']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.success))),
                        Text(smDiscountAmount(l['amount_rwf']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.success)),
                      ])
                    : Row(children: [
                        Expanded(child: Text(_lineName(l, it, items.length == 1), style: KLType.body(c.ink))),
                        Text(smRwf(l['amount_rwf']), style: KLType.body(c.ink)),
                      ]),
              ),
          ],
          const Divider(height: 14),
          Row(children: [
            Expanded(child: Text(p['price_status'] == 'estimated' ? 'Estimated total' : 'Total', style: TextStyle(fontWeight: FontWeight.w900, color: c.primary))),
            Text(p['price_status'] == 'quote' ? tr('By quotation') : smRwf(p['total_rwf']), style: TextStyle(fontWeight: FontWeight.w900, color: c.primary)),
          ]),
          const SizedBox(height: 4),
          Text('${tr('Takes about')} ${smDuration(nbInt(p['duration_minutes']))}.${loading ? ' ${tr('Updating…')}' : ''}', style: KLType.caption(c.inkTertiary)),
          if (p['price_status'] == 'estimated')
            Text('This is a starting price. If the job turns out bigger, the provider asks you before changing it.', style: TextStyle(fontSize: 11, color: c.warning)),
          if (missing.isNotEmpty) Text(nbStr(missing.first['message']), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.warning)),
        ]),
      ),
    );
  }
}

/* ------------------------------ the editor ------------------------------ */

int _uid = 0;
String _newKey() => 'k${++_uid}';

/// A stable key for an item of a list being edited (its server id, else a local one).
String _keyOf(Json x) => nbStr(x['id']).isNotEmpty ? nbStr(x['id']) : nbStr(x['_k']);

class _NumberField extends StatelessWidget {
  const _NumberField({required this.fieldKey, required this.label, required this.value, required this.onChanged, this.hint});
  final String fieldKey;
  final String label;
  final Object? value;
  final ValueChanged<int> onChanged;
  final String? hint;

  @override
  Widget build(BuildContext context) => TextFormField(
        key: ValueKey(fieldKey),
        initialValue: value == null || '$value'.isEmpty ? '' : '${nbInt(value)}',
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
        decoration: InputDecoration(labelText: tr(label), hintText: hint == null ? null : tr(hint!), isDense: true),
        onChanged: (t) => onChanged(int.tryParse(t) ?? 0),
      );
}

class _WordField extends StatelessWidget {
  const _WordField({required this.fieldKey, required this.label, required this.value, required this.onChanged, this.max = 60, this.hint});
  final String fieldKey;
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final int max;
  final String? hint;

  @override
  Widget build(BuildContext context) => TextFormField(
        key: ValueKey(fieldKey),
        initialValue: value,
        inputFormatters: [LengthLimitingTextInputFormatter(max)],
        decoration: InputDecoration(labelText: tr(label), hintText: hint == null ? null : tr(hint!), isDense: true),
        onChanged: onChanged,
      );
}

class _Section extends StatefulWidget {
  const _Section({required this.title, required this.hint, required this.count, required this.children, this.open = false});
  final String title;
  final String hint;
  final int count;
  final List<Widget> children;
  final bool open;

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  late bool _open = widget.open || widget.count > 0;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${tr(widget.title)}${widget.count > 0 ? ' (${widget.count})' : ''}', style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
                  Text(widget.hint, style: KLType.caption(c.inkTertiary)),
                ]),
              ),
              Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: c.inkSecondary),
            ]),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, w) in widget.children.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 8), child: w),
            ]),
          ),
      ]),
    );
  }
}

Widget _addButton(String label, VoidCallback onTap) =>
    Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: onTap, icon: const Icon(Icons.add_rounded, size: 16), label: Text(label)));

Widget _removeButton(BuildContext context, String label, VoidCallback onTap) =>
    IconButton(tooltip: tr(label), onPressed: onTap, icon: Icon(Icons.delete_outline_rounded, color: nbColors(context).danger));

Widget _card(BuildContext context, List<Widget> children) => Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: nbColors(context).fill, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, w) in children.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 8), child: w),
      ]),
    );

const _lengths = [15, 30, 45, 60, 75, 90, 120, 150, 180, 240];
const _takes = [10, 15, 20, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300, 360, 480];
const _extraMinutes = [0, 5, 10, 15, 20, 30, 45, 60, 90, 120, 180];

/// The pricing of one service, for a provider (or a super admin's template).
/// [value] = { pricing, duration_minutes, option_groups, add_ons, quantities,
/// requirements }; ids already there are kept so bookings stay linked.
class ServiceConfigEditor extends StatelessWidget {
  const ServiceConfigEditor({super.key, required this.value, required this.onChanged, this.models});
  final Json value;
  final ValueChanged<Json> onChanged;
  final List<String>? models;

  Json get _pricing => value['pricing'] is Map ? nbMap(value['pricing']) : {'model': 'FIXED', 'price_rwf': 0};
  List<Json> _list(String key) => nbList(value[key]);
  void _set(Json patch) => onChanged({...value, ...patch});
  void _setPricing(Json patch) => _set({'pricing': {..._pricing, ...patch}});
  void _setItem(String key, int i, Json patch) => _set({key: [for (final (j, x) in _list(key).indexed) j == i ? {...x, ...patch} : x]});
  void _removeItem(String key, int i) => _set({key: [for (final (j, x) in _list(key).indexed) if (j != i) x]});
  void _addItem(String key, Json item) => _set({key: [..._list(key), {...item, '_k': _newKey()}]});

  void _changeModel(String model) {
    final next = {..._pricing, 'model': model};
    if (model == 'DURATION' && nbList(next['durations']).isEmpty) {
      next['durations'] = [{'minutes': 60, 'price_rwf': nbInt(_pricing['price_rwf']) == 0 ? 10000 : nbInt(_pricing['price_rwf']), '_k': _newKey()}];
    }
    if (model == 'PACKAGE' && (next['includes'] as List? ?? const []).isEmpty) next['includes'] = [''];
    if (model == 'PER_UNIT') {
      next['unit'] = nbStr(next['unit']).isEmpty ? 'item' : next['unit'];
      next['unit_label'] = nbStr(next['unit_label']).isEmpty ? 'item' : next['unit_label'];
      next['min_quantity'] = nbInt(next['min_quantity']) == 0 ? 1 : next['min_quantity'];
      next['max_quantity'] = nbInt(next['max_quantity']) == 0 ? 50 : next['max_quantity'];
    }
    final patch = <String, dynamic>{'pricing': next};
    if (model == 'QUOTATION' && _list('requirements').isEmpty) {
      patch['requirements'] = [{'label': 'Tell us about the job', 'kind': 'text', 'required': true, 'choices': <String>[], '_k': _newKey()}];
    }
    _set(patch);
  }

  @override
  Widget build(BuildContext context) {
    final pricing = _pricing;
    final model = nbStr(pricing['model']).isEmpty ? 'FIXED' : nbStr(pricing['model']);
    final allowed = (models?.isNotEmpty ?? false) ? models! : smModelLabel.keys.toList();
    final duration = nbInt(value['duration_minutes']) == 0 ? 30 : nbInt(value['duration_minutes']);
    final includes = (pricing['includes'] as List? ?? const []).map((e) => '$e').toList();
    final durations = nbList(pricing['durations']);
    final quotation = model == 'QUOTATION';
    final items = <Widget>[
      DropdownButtonFormField<String>(
        key: ValueKey('model-$model'),
        initialValue: allowed.contains(model) ? model : allowed.first,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr('How is it priced?')),
        items: [for (final m in allowed) DropdownMenuItem(value: m, child: Text(smModelLabel[m] ?? m))],
        onChanged: (m) => m == null ? null : _changeModel(m),
      ),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (const ['FIXED', 'PACKAGE', 'STARTING_FROM'].contains(model))
          Expanded(child: _NumberField(fieldKey: 'price-$model', label: model == 'STARTING_FROM' ? 'Starting price (RWF)' : 'Price (RWF)', value: pricing['price_rwf'], onChanged: (n) => _setPricing({'price_rwf': n}))),
        if (model == 'VARIANT') Expanded(child: _NumberField(fieldKey: 'price-variant', label: 'Base price (RWF, often 0)', value: pricing['price_rwf'], onChanged: (n) => _setPricing({'price_rwf': n}))),
        if (model == 'PER_UNIT')
          Expanded(child: _NumberField(fieldKey: 'price-unit', label: '${tr('Price per')} ${nbStr(pricing['unit_label']).isEmpty ? 'unit' : nbStr(pricing['unit_label'])} (RWF)', value: pricing['price_rwf'], onChanged: (n) => _setPricing({'price_rwf': n}))),
        if (quotation) Expanded(child: _NumberField(fieldKey: 'price-from', label: 'Usually from (RWF, optional)', value: pricing['price_from_rwf'], onChanged: (n) => _setPricing({'price_from_rwf': n}))),
        if (model != 'DURATION') ...[
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: duration,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('How long it takes'), isDense: true),
              items: [for (final m in ({..._takes, duration}.toList()..sort())) DropdownMenuItem(value: m, child: Text(smDuration(m)))],
              onChanged: (m) => _set({'duration_minutes': m ?? duration}),
            ),
          ),
        ],
      ]),
      if (model == 'PER_UNIT')
        Row(children: [
          Expanded(child: _WordField(fieldKey: 'unit-label', label: 'Sold per', hint: 'kg, shirt, room', max: 30, value: nbStr(pricing['unit_label']), onChanged: (t) => _setPricing({'unit_label': t}))),
          const SizedBox(width: 8),
          Expanded(child: _NumberField(fieldKey: 'unit-min', label: 'Fewest', value: pricing['min_quantity'], onChanged: (n) => _setPricing({'min_quantity': n < 1 ? 1 : n}))),
          const SizedBox(width: 8),
          Expanded(child: _NumberField(fieldKey: 'unit-max', label: 'Most', value: pricing['max_quantity'], onChanged: (n) => _setPricing({'max_quantity': n}))),
        ]),
      if (model == 'DURATION')
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _label(context, 'Lengths and their prices'),
          for (final (i, d) in durations.indexed)
            Padding(
              key: ValueKey('len-${_keyOf(d)}'),
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: nbInt(d['minutes']),
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('Minutes'), isDense: true),
                    items: [for (final m in ({..._lengths, nbInt(d['minutes'])}.toList()..sort())) DropdownMenuItem(value: m, child: Text(smDuration(m)))],
                    onChanged: (m) => _setPricing({'durations': [for (final (j, x) in durations.indexed) j == i ? {...x, 'minutes': m} : x]}),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _NumberField(
                    fieldKey: 'len-price-${_keyOf(d)}',
                    label: 'Price (RWF)',
                    value: d['price_rwf'],
                    onChanged: (n) => _setPricing({'durations': [for (final (j, x) in durations.indexed) j == i ? {...x, 'price_rwf': n} : x]}),
                  ),
                ),
                _removeButton(context, 'Remove this length', () => _setPricing({'durations': [for (final (j, x) in durations.indexed) if (j != i) x]})),
              ]),
            ),
          _addButton('Add a length', () => _setPricing({'durations': [...durations, {'minutes': 90, 'price_rwf': 0, '_k': _newKey()}]})),
        ]),
      if (model == 'PACKAGE')
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _label(context, 'What the package includes'),
          for (final (i, x) in includes.indexed)
            Padding(
              key: ValueKey('inc-$i-${includes.length}'),
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Expanded(child: _WordField(fieldKey: 'inc-$i-${includes.length}', label: 'Item', hint: 'e.g. Haircut', value: x, onChanged: (t) => _setPricing({'includes': [for (final (j, y) in includes.indexed) j == i ? t : y]}))),
                _removeButton(context, 'Remove', () => _setPricing({'includes': [for (final (j, y) in includes.indexed) if (j != i) y]})),
              ]),
            ),
          _addButton('Add an item', () => _setPricing({'includes': [...includes, '']})),
        ]),
      _NumberField(fieldKey: 'minimum', label: 'Minimum charge (RWF, optional)', value: nbInt(pricing['minimum_charge_rwf']) == 0 ? '' : pricing['minimum_charge_rwf'], onChanged: (n) => _setPricing({'minimum_charge_rwf': n})),
      if (!quotation)
        _Section(title: 'Choices', hint: 'Vehicle type, style, length… the customer picks', count: _list('option_groups').length, children: [
          for (final (gi, g) in _list('option_groups').indexed)
            KeyedSubtree(
              key: ValueKey('group-${_keyOf(g)}'),
              child: _card(context, [
                Row(children: [
                  Expanded(child: _WordField(fieldKey: 'group-name-${_keyOf(g)}', label: 'Choice name', hint: 'e.g. Vehicle type', value: nbStr(g['name']), onChanged: (t) => _setItem('option_groups', gi, {'name': t}))),
                  _removeButton(context, 'Remove this choice', () => _removeItem('option_groups', gi)),
                ]),
                Wrap(spacing: 4, children: [
                  FilterChip(label: const Text('Must choose'), selected: g['required'] == true, onSelected: (on) => _setItem('option_groups', gi, {'required': on})),
                  FilterChip(label: const Text('Can pick several'), selected: g['kind'] == 'multiple', onSelected: (on) => _setItem('option_groups', gi, {'kind': on ? 'multiple' : 'single'})),
                ]),
                for (final (oi, o) in nbList(g['options']).indexed)
                  Row(key: ValueKey('opt-${_keyOf(o)}'), children: [
                    Expanded(
                      flex: 3,
                      child: _WordField(
                        fieldKey: 'opt-name-${_keyOf(o)}',
                        label: 'Option',
                        hint: 'e.g. SUV',
                        value: nbStr(o['name']),
                        onChanged: (t) => _setItem('option_groups', gi, {'options': [for (final (j, x) in nbList(g['options']).indexed) j == oi ? {...x, 'name': t} : x]}),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 2,
                      child: _NumberField(
                        fieldKey: 'opt-price-${_keyOf(o)}',
                        label: 'RWF',
                        value: o['price_rwf'],
                        onChanged: (n) => _setItem('option_groups', gi, {'options': [for (final (j, x) in nbList(g['options']).indexed) j == oi ? {...x, 'price_rwf': n} : x]}),
                      ),
                    ),
                    _removeButton(context, 'Remove this option', () => _setItem('option_groups', gi, {'options': [for (final (j, x) in nbList(g['options']).indexed) if (j != oi) x]})),
                  ]),
                _addButton('Add an option', () => _setItem('option_groups', gi, {'options': [...nbList(g['options']), {'name': '', 'price_rwf': 0, 'duration_minutes': 0, '_k': _newKey()}]})),
              ]),
            ),
          _addButton('Add a choice', () => _addItem('option_groups', {'name': '', 'kind': 'single', 'required': true, 'options': [{'name': '', 'price_rwf': 0, 'duration_minutes': 0, '_k': _newKey()}]})),
        ]),
      if (!quotation)
        _Section(title: 'Extras', hint: 'Optional things customers can add', count: _list('add_ons').length, children: [
          for (final (i, a) in _list('add_ons').indexed)
            KeyedSubtree(
              key: ValueKey('extra-${_keyOf(a)}'),
              child: _card(context, [
                Row(children: [
                  Expanded(child: _WordField(fieldKey: 'extra-name-${_keyOf(a)}', label: 'Extra', hint: 'e.g. Hot towel', value: nbStr(a['name']), onChanged: (t) => _setItem('add_ons', i, {'name': t}))),
                  _removeButton(context, 'Remove this extra', () => _removeItem('add_ons', i)),
                ]),
                Row(children: [
                  Expanded(child: _NumberField(fieldKey: 'extra-price-${_keyOf(a)}', label: 'Price (RWF)', value: a['price_rwf'], onChanged: (n) => _setItem('add_ons', i, {'price_rwf': n}))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: nbInt(a['duration_minutes']),
                      isExpanded: true,
                      decoration: InputDecoration(labelText: tr('Extra time'), isDense: true),
                      items: [for (final m in ({..._extraMinutes, nbInt(a['duration_minutes'])}.toList()..sort())) DropdownMenuItem(value: m, child: Text(m == 0 ? 'No extra time' : '+${smDuration(m)}'))],
                      onChanged: (m) => _setItem('add_ons', i, {'duration_minutes': m ?? 0}),
                    ),
                  ),
                ]),
              ]),
            ),
          _addButton('Add an extra', () => _addItem('add_ons', {'name': '', 'price_rwf': 0, 'duration_minutes': 0, 'max_quantity': 1})),
        ]),
      if (!quotation)
        _Section(title: 'Counted items', hint: 'Bedrooms, shirts, suits… priced each', count: _list('quantities').length, children: [
          for (final (i, q) in _list('quantities').indexed)
            KeyedSubtree(
              key: ValueKey('qty-${_keyOf(q)}'),
              child: _card(context, [
                Row(children: [
                  Expanded(child: _WordField(fieldKey: 'qty-name-${_keyOf(q)}', label: 'Item', hint: 'e.g. Bedrooms', value: nbStr(q['name']), onChanged: (t) => _setItem('quantities', i, {'name': t}))),
                  _removeButton(context, 'Remove this item', () => _removeItem('quantities', i)),
                ]),
                Row(children: [
                  Expanded(child: _NumberField(fieldKey: 'qty-price-${_keyOf(q)}', label: 'Price each (RWF)', value: q['price_rwf'], onChanged: (n) => _setItem('quantities', i, {'price_rwf': n}))),
                  const SizedBox(width: 8),
                  Expanded(child: _NumberField(fieldKey: 'qty-inc-${_keyOf(q)}', label: 'Included free', value: q['included'], onChanged: (n) => _setItem('quantities', i, {'included': n}))),
                ]),
                Row(children: [
                  Expanded(child: _NumberField(fieldKey: 'qty-min-${_keyOf(q)}', label: 'Fewest', value: q['min'], onChanged: (n) => _setItem('quantities', i, {'min': n}))),
                  const SizedBox(width: 8),
                  Expanded(child: _NumberField(fieldKey: 'qty-max-${_keyOf(q)}', label: 'Most', value: q['max'], onChanged: (n) => _setItem('quantities', i, {'max': n}))),
                ]),
              ]),
            ),
          _addButton('Add a counted item', () => _addItem('quantities', {'name': '', 'unit': 'item', 'price_rwf': 0, 'included': 0, 'min': 0, 'max': 20, 'minutes_per_unit': 0})),
        ]),
      _Section(
        title: 'Questions before booking',
        hint: quotation ? 'What you need to know to price the job' : 'Address, sizes, anything you need to know',
        count: _list('requirements').length,
        open: quotation,
        children: [
          for (final (i, r) in _list('requirements').indexed)
            KeyedSubtree(
              key: ValueKey('rq-${_keyOf(r)}'),
              child: _card(context, [
                Row(children: [
                  Expanded(child: _WordField(fieldKey: 'rq-label-${_keyOf(r)}', label: 'Question', hint: 'e.g. How many square metres?', max: 120, value: nbStr(r['label']), onChanged: (t) => _setItem('requirements', i, {'label': t}))),
                  _removeButton(context, 'Remove this question', () => _removeItem('requirements', i)),
                ]),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: const ['text', 'number', 'choice', 'yes_no'].contains(nbStr(r['kind'])) ? nbStr(r['kind']) : 'text',
                      isExpanded: true,
                      decoration: InputDecoration(labelText: tr('Answer type'), isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'text', child: Text('Text')),
                        DropdownMenuItem(value: 'number', child: Text('Number')),
                        DropdownMenuItem(value: 'choice', child: Text('Choose one')),
                        DropdownMenuItem(value: 'yes_no', child: Text('Yes or no')),
                      ],
                      onChanged: (k) {
                        final choices = (r['choices'] as List? ?? const []);
                        _setItem('requirements', i, {'kind': k, 'choices': k == 'choice' ? (choices.isEmpty ? ['', ''] : choices) : <String>[]});
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(label: const Text('Required'), selected: r['required'] == true, onSelected: (on) => _setItem('requirements', i, {'required': on})),
                ]),
                if (r['kind'] == 'choice') ...[
                  for (final (ci, ch) in (r['choices'] as List? ?? const []).indexed)
                    _WordField(
                      fieldKey: 'rq-ch-${_keyOf(r)}-$ci',
                      label: '${tr('Answer')} ${ci + 1}',
                      max: 40,
                      value: '$ch',
                      onChanged: (t) => _setItem('requirements', i, {'choices': [for (final (j, x) in (r['choices'] as List).indexed) j == ci ? t : x]}),
                    ),
                  _addButton('Add an answer', () => _setItem('requirements', i, {'choices': [...(r['choices'] as List? ?? const []), '']})),
                ],
              ]),
            ),
          _addButton('Add a question', () => _addItem('requirements', {'label': '', 'kind': 'text', 'required': false, 'choices': <String>[]})),
        ],
      ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, w) in items.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 12), child: w),
    ]);
  }
}

// ------------------------------- the simple form -------------------------------

/// The words when the server sent none (the backend's FORM_WORDS_DEFAULT).
const Json smFormWordsDefault = {
  'service_name': 'e.g. Standard service',
  'types': 'types',
  'type_group': 'Type',
  'type_name': 'e.g. Small, Large',
  'extra_name': 'e.g. Something customers can add',
  'description': 'What customers get',
};

/// The category's words over the defaults (`form_words` from the categories list).
Json smFormWords(Object? given) => {...smFormWordsDefault, for (final e in nbMap(given).entries) if (nbStr(e.value).isNotEmpty) e.key: nbStr(e.value)};

const _typeLengths = [10, 15, 20, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300, 360, 420, 480];
String _capital(String t) => t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';

/// Whether the simple form can show a configuration as it is: one price and
/// one time, or one list of types (each with its own time and price), plus
/// extras. Anything else (per kg, packages, quotations, questions…) opens in
/// [ServiceConfigEditor]. The website's isSimpleConfig.
bool smIsSimpleConfig(Json v) {
  final p = v['pricing'] is Map ? nbMap(v['pricing']) : {'model': 'FIXED'};
  if (nbList(v['quantities']).isNotEmpty || nbList(v['requirements']).isNotEmpty || nbInt(p['minimum_charge_rwf']) > 0) return false;
  final groups = nbList(v['option_groups']);
  final model = nbStr(p['model']).isEmpty ? 'FIXED' : nbStr(p['model']);
  if (model == 'FIXED') return groups.isEmpty;
  if (model == 'VARIANT') {
    if (groups.length != 1 || nbInt(p['price_rwf']) > 0) return false;
    final g = groups.first;
    return nbStr(nbMap(g['show_if'])['group_id']).isEmpty && g['kind'] != 'multiple' && g['required'] != false;
  }
  return false;
}

/// Types as the server keeps them: the shortest type's time is the service's
/// time and each type adds the difference, so every type takes exactly the
/// time it was given (the server adds base + option minutes).
Json _withTypes(Json v, List<Json> types, Json words, [Json? group]) {
  final fixed = [for (final t in types) {...t, 'minutes': nbInt(t['minutes']).clamp(10, 480)}];
  final base = fixed.map((t) => nbInt(t['minutes'])).reduce((a, b) => a < b ? a : b);
  final g = group ?? (nbList(v['option_groups']).firstOrNull ?? <String, dynamic>{});
  return {
    ...v,
    'pricing': {'model': 'VARIANT', 'price_rwf': 0},
    'duration_minutes': base,
    'option_groups': [
      {
        ...g,
        'name': nbStr(g['name']).isEmpty ? words['type_group'] : g['name'],
        'kind': 'single',
        'required': true,
        'options': [for (final t in fixed) {for (final e in t.entries) if (e.key != 'minutes') e.key: e.value, 'duration_minutes': nbInt(t['minutes']) - base}],
      },
    ],
  };
}

Json _withoutTypes(Json v, int price, int minutes) => {...v, 'pricing': {'model': 'FIXED', 'price_rwf': price}, 'duration_minutes': minutes, 'option_groups': <Json>[]};

/// A configuration the simple form can show, keeping what it can (the full
/// editor's "Use the simple form"). The website's toSimpleConfig.
Json smToSimpleConfig(Json v, [Json words = smFormWordsDefault]) {
  if (smIsSimpleConfig(v)) return v;
  final p = v['pricing'] is Map ? nbMap(v['pricing']) : <String, dynamic>{};
  final base = {...v, 'quantities': <Json>[], 'requirements': <Json>[]};
  final duration = nbInt(v['duration_minutes']) == 0 ? 30 : nbInt(v['duration_minutes']);
  var types = <Json>[];
  Json? group;
  if (p['model'] == 'DURATION') {
    types = [for (final d in nbList(p['durations'])) {'name': smDuration(nbInt(d['minutes'])), 'minutes': nbInt(d['minutes']), 'price_rwf': nbInt(d['price_rwf']), '_k': _newKey()}];
  } else {
    group = nbList(v['option_groups']).where((g) => nbStr(nbMap(g['show_if'])['group_id']).isEmpty && nbList(g['options']).isNotEmpty).firstOrNull;
    if (group != null) {
      types = [
        for (final o in nbList(group['options']))
          {'id': o['id'], 'name': nbStr(o['name']), 'minutes': (duration + nbInt(o['duration_minutes'])).clamp(10, 480), 'price_rwf': nbInt(p['price_rwf']) + nbInt(o['price_rwf'])},
      ];
    }
  }
  // Lengths become new types (named by the category); a choice keeps its own name and id.
  if (types.isNotEmpty) return _withTypes(base, types, words, group == null ? <String, dynamic>{} : {'id': group['id'], 'name': group['name']});
  final price = nbInt(p['price_rwf']) > 0 ? nbInt(p['price_rwf']) : nbInt(p['price_from_rwf']);
  return _withoutTypes(base, price, duration);
}

/// Several default services of one category as one service whose types are
/// those services, each with its own time and lowest price; their extras merged
/// by name. The server builds the same (`from-template` with `template_ids`);
/// this is what the form shows before it is saved. The website's combineTemplates.
Json smCombineTemplates(List<Json> templates, String categoryName) {
  final types = [
    for (final t in templates) {'name': nbStr(t['name']), 'minutes': (nbInt(t['duration_minutes']) == 0 ? 30 : nbInt(t['duration_minutes'])).clamp(10, 480), 'price_rwf': nbInt(t['from_price_rwf']), '_k': _newKey()},
  ];
  final seen = <String>{};
  final extras = <Json>[];
  for (final t in templates) {
    for (final a in nbList(t['add_ons'])) {
      final key = nbStr(a['name']).trim().toLowerCase();
      if (key.isEmpty || !seen.add(key)) continue;
      extras.add({'name': nbStr(a['name']), 'price_rwf': nbInt(a['price_rwf']), 'duration_minutes': nbInt(a['duration_minutes']), 'max_quantity': nbInt(a['max_quantity']) == 0 ? 1 : nbInt(a['max_quantity']), '_k': _newKey()});
    }
  }
  final config = _withTypes({'quantities': <Json>[], 'requirements': <Json>[], 'add_ons': extras.take(20).toList(), 'option_groups': <Json>[]}, types, smFormWordsDefault, {'name': 'Service'});
  return {'name': categoryName, 'category': templates.isEmpty ? '' : nbStr(templates.first['category']), 'description': '', ...config};
}

class _LengthPicker extends StatelessWidget {
  const _LengthPicker({required this.fieldKey, required this.label, required this.value, required this.onChanged});
  final String fieldKey;
  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
        key: ValueKey('$fieldKey-$value'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr(label), isDense: true),
        items: [for (final m in ({..._typeLengths, value}.toList()..sort())) DropdownMenuItem(value: m, child: Text(smDuration(m)))],
        onChanged: (m) => m != null && m >= 10 ? onChanged(m) : null,
      );
}

/// The provider's form, kept short (the website's SimpleServiceEditor): one
/// price and one time, or types each with their own time and price; then
/// extras. The examples come from the category ([words], `form_words`). It
/// edits the same configuration as [ServiceConfigEditor].
class SimpleServiceEditor extends StatelessWidget {
  const SimpleServiceEditor({super.key, required this.value, required this.onChanged, this.words = smFormWordsDefault});
  final Json value;
  final ValueChanged<Json> onChanged;
  final Json words;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final w = smFormWords(words);
    final v = value;
    final pricing = v['pricing'] is Map ? nbMap(v['pricing']) : {'model': 'FIXED', 'price_rwf': 0};
    final hasTypes = pricing['model'] == 'VARIANT';
    final base = nbInt(v['duration_minutes']) >= 10 ? nbInt(v['duration_minutes']) : 30;
    final types = hasTypes ? [for (final o in nbList(nbList(v['option_groups']).firstOrNull?['options'])) {...o, 'minutes': base + nbInt(o['duration_minutes'])}] : <Json>[];
    final extras = nbList(v['add_ons']);
    void setTypes(List<Json> next) {
      if (next.isNotEmpty) {
        onChanged(_withTypes(v, next, w));
      } else {
        onChanged(_withoutTypes(v, types.isEmpty ? 0 : nbInt(types.first['price_rwf']), types.isEmpty ? base : nbInt(types.first['minutes'])));
      }
    }

    void setType(int i, Json patch) => setTypes([for (final (j, t) in types.indexed) j == i ? {...t, ...patch} : t]);
    void setExtras(List<Json> next) => onChanged({...v, 'add_ons': next});
    void setExtra(int i, Json patch) => setExtras([for (final (j, x) in extras.indexed) j == i ? {...x, ...patch} : x]);
    final typesWord = nbStr(w['types']);

    Widget box({required Key key, required String title, required String hint, required List<Widget> children}) => Container(
          key: key,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
            Text(hint, style: KLType.caption(c.inkTertiary)),
            for (final child in children) Padding(padding: const EdgeInsets.only(top: 8), child: child),
          ]),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!hasTypes) ...[
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _NumberField(fieldKey: 'simple-price', label: 'Price (RWF)', hint: 'e.g. 3000', value: nbInt(pricing['price_rwf']) == 0 ? '' : pricing['price_rwf'], onChanged: (n) => onChanged({...v, 'pricing': {...pricing, 'price_rwf': n}}))),
          const SizedBox(width: 8),
          Expanded(child: _LengthPicker(fieldKey: 'simple-time', label: 'How long it takes', value: base, onChanged: (m) => onChanged({...v, 'duration_minutes': m}))),
        ]),
        const SizedBox(height: 12),
      ],
      box(
        key: const ValueKey('simple-types'),
        title: '${_capital(typesWord)}${types.isNotEmpty ? ' (${types.length})' : ''}',
        hint: hasTypes ? 'Each one has its own time and price.' : 'Only if it comes in different $typesWord, each with its own time and price.',
        children: [
          for (final (i, t) in types.indexed)
            _card(context, [
              Row(children: [
                Expanded(child: _WordField(fieldKey: 'type-name-${_keyOf(t)}', label: 'Name', hint: nbStr(w['type_name']), value: nbStr(t['name']), onChanged: (s) => setType(i, {'name': s}))),
                _removeButton(context, 'Remove', () => setTypes([for (final (j, x) in types.indexed) if (j != i) x])),
              ]),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: _LengthPicker(fieldKey: 'type-time-${_keyOf(t)}', label: 'Time', value: nbInt(t['minutes']), onChanged: (m) => setType(i, {'minutes': m}))),
                const SizedBox(width: 8),
                Expanded(child: _NumberField(fieldKey: 'type-price-${_keyOf(t)}', label: 'Price (RWF)', hint: 'e.g. 3000', value: nbInt(t['price_rwf']) == 0 ? '' : t['price_rwf'], onChanged: (n) => setType(i, {'price_rwf': n}))),
              ]),
            ]),
          KeyedSubtree(
            key: const ValueKey('simple-add-type'),
            child: _addButton(types.isNotEmpty ? 'Add another' : 'Add $typesWord', () {
              setTypes(types.isNotEmpty
                  ? [...types, {'name': '', 'minutes': nbInt(types.last['minutes']), 'price_rwf': 0, '_k': _newKey()}]
                  : [{'name': '', 'minutes': base, 'price_rwf': nbInt(pricing['price_rwf']), '_k': _newKey()}]);
            }),
          ),
        ],
      ),
      const SizedBox(height: 12),
      box(
        key: const ValueKey('simple-extras'),
        title: '${tr('Extras')}${extras.isNotEmpty ? ' (${extras.length})' : ''}',
        hint: 'Only if customers can add something, for a price.',
        children: [
          for (final (i, x) in extras.indexed)
            _card(context, [
              Row(children: [
                Expanded(child: _WordField(fieldKey: 'extra-name-${_keyOf(x)}', label: 'Extra', hint: nbStr(w['extra_name']), value: nbStr(x['name']), onChanged: (s) => setExtra(i, {'name': s}))),
                _removeButton(context, 'Remove this extra', () => setExtras([for (final (j, y) in extras.indexed) if (j != i) y])),
              ]),
              Row(children: [
                Expanded(child: _NumberField(fieldKey: 'extra-price-${_keyOf(x)}', label: 'Price (RWF)', hint: 'e.g. 500', value: nbInt(x['price_rwf']) == 0 ? '' : x['price_rwf'], onChanged: (n) => setExtra(i, {'price_rwf': n}))),
                const Spacer(),
              ]),
            ]),
          KeyedSubtree(
            key: const ValueKey('simple-add-extra'),
            child: _addButton('Add an extra', () => setExtras([...extras, {'name': '', 'price_rwf': 0, 'duration_minutes': 0, 'max_quantity': 1, '_k': _newKey()}])),
          ),
        ],
      ),
    ]);
  }
}

Json _clean(Json x) => {for (final e in x.entries) if (e.key != '_k') e.key: e.value};

/// The configuration as the server expects it (empty names and local keys dropped).
Json smConfigBody(Json v) {
  bool named(Json x) => nbStr(x['name']).trim().isNotEmpty;
  final pricing = _clean(v['pricing'] is Map ? nbMap(v['pricing']) : {'model': 'FIXED'});
  if (pricing['includes'] is List) pricing['includes'] = (pricing['includes'] as List).map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
  if (pricing['durations'] is List) pricing['durations'] = nbList(pricing['durations']).map(_clean).toList();
  return {
    'pricing': pricing,
    'duration_minutes': v['duration_minutes'],
    'option_groups': [
      for (final g in nbList(v['option_groups']).where(named)) {..._clean(g), 'options': nbList(g['options']).where(named).map(_clean).toList()},
    ],
    'add_ons': nbList(v['add_ons']).where(named).map(_clean).toList(),
    'quantities': nbList(v['quantities']).where(named).map(_clean).toList(),
    'requirements': [
      for (final r in nbList(v['requirements']).where((r) => nbStr(r['label']).trim().isNotEmpty))
        {..._clean(r), 'choices': (r['choices'] as List? ?? const []).map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList()},
    ],
  };
}

/// The editable configuration of a service or template (the keys the editor uses).
Json smConfigOf(Json s) => {
      'pricing': s['pricing'] is Map ? nbMap(s['pricing']) : {'model': 'FIXED', 'price_rwf': nbInt(s['price_rwf'])},
      'duration_minutes': nbInt(s['duration_minutes']) == 0 ? 30 : nbInt(s['duration_minutes']),
      'option_groups': nbList(s['option_groups']),
      'add_ons': nbList(s['add_ons']),
      'quantities': nbList(s['quantities']),
      'requirements': nbList(s['requirements']),
    };
