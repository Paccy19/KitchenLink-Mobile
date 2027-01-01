import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../state/admin_session.dart';
import '../../ui/format.dart';
import '../../ui/query.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

const _services = [
  ('food', 'Food (home page)'),
  ('grocery', 'Groceries'),
  ('taxi', 'Taxi'),
  ('marketplace', 'Marketplace'),
];

// A customer's advert belongs in a service's list once it is paid; before that it is a request.
bool _isRequest(Json a) => jstr(a['source']) == 'customer' && const ['pending_review', 'awaiting_payment', 'payment_pending'].contains(jstr(a['status']));
const _requestLabel = {'pending_review': 'To review', 'awaiting_payment': 'Approved, not paid yet', 'payment_pending': 'Paying on the phone'};
String _rwf(Object? n) => 'RWF ${jint(n).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';

bool _running(Json a) {
  if (a['is_active'] == false) return false;
  final now = DateTime.now();
  final starts = DateTime.tryParse(jstr(a['starts_at']));
  final ends = DateTime.tryParse(jstr(a['ends_at']));
  return (starts == null || !starts.isAfter(now)) && (ends == null || ends.isAfter(now));
}

/// Hero adverts (owner): the pictures with a short description that turn every
/// 5 seconds at the top of each service (Food, Groceries, Taxi, Marketplace).
/// A service with no running advert shows KitchenLink's default slides.
/// The website's AdminHeroAdvertsPage.
class HeroAdvertsPage extends StatefulWidget {
  const HeroAdvertsPage({super.key});

  @override
  State<HeroAdvertsPage> createState() => _HeroAdvertsPageState();
}

class _HeroAdvertsPageState extends State<HeroAdvertsPage> {
  late final session = context.read<AdminSession>();
  late final query = Query<Json>(() async => jmap(await session.api.heroAdverts()), client: session.client);
  Object? error;

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> _edit({Json? advert, String service = 'food'}) async {
    final saved = await showAppSheet<bool>(context, _AdvertSheet(advert: advert, service: service));
    if (saved == true) await query.load();
  }

  /// Approve (they may pay) or reject with the reason they see.
  Future<void> _review(Json a, {required bool approve}) async {
    String? reason;
    if (!approve) {
      final field = TextEditingController();
      reason = await showDialog<String>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Why is it not approved? They will see this.'),
          content: TextField(key: const Key('reject-reason'), controller: field, autofocus: true, maxLines: 3),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Back')),
            FilledButton(onPressed: () => Navigator.pop(d, field.text.trim()), child: const Text('Reject')),
          ],
        ),
      );
      if (reason == null || reason.isEmpty) return;
    }
    try {
      if (approve) {
        await session.api.approveHeroAdvert(jstr(a['id']));
      } else {
        await session.api.rejectHeroAdvert(jstr(a['id']), reason!);
      }
      setState(() => error = null);
      await query.load();
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  Future<void> _delete(Json a) async {
    if (!await confirmDialog(context, 'Delete “${jstr(a['title'])}”?', confirm: 'Delete', danger: true)) return;
    try {
      await session.api.deleteHeroAdvert(jstr(a['id']));
      await query.load();
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return PageBody(onRefresh: query.load, children: [
      PageHeader(
        title: 'Hero adverts',
        description: "The pictures at the top of each service, each with a short description under it. They change every 5 seconds. A service with no advert running shows KitchenLink's own pictures.",
        action: SmallButton('Add an advert', icon: Icons.add, primary: true, onPressed: () => _edit()),
      ),
      if (error != null) ErrorNote(error: error),
      QueryView<Json>(
        query: query,
        builder: (context, data) {
          final all = jlist(data['adverts']);
          final requests = all.where(_isRequest).toList();
          final adverts = all.where((a) => jstr(a['source']) != 'customer' || (jstr(a['status']) != 'rejected' && !_isRequest(a))).toList();
          final defaults = jmap(data['defaults']);
          final week = jint(jmap(data['advertise'])['price_per_week_rwf']);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: SectionCard(
                key: const Key('advert-requests'),
                title: 'Adverts people asked for',
                description:
                    'Anyone with an account can advertise for ${week > 0 ? _rwf(week) : 'a weekly price'} a week. Approve it and they pay by mobile money; it shows as soon as it is paid, for the weeks paid. The money goes to KitchenLink\'s account.',
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (requests.isEmpty) Text('No requests right now.', style: TextStyle(fontSize: 13, color: p.muted)),
                  for (final a in requests)
                    Padding(
                      key: Key('advert-request-${jstr(a['id'])}'),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        _Picture(url: _absolute(jstr(a['image_url']))),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              Text(jstr(a['title']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text)),
                              ToneBadge(_requestLabel[jstr(a['status'])] ?? jstr(a['status']), tone: jstr(a['status']) == 'pending_review' ? Tone.amber : Tone.green),
                            ]),
                            if (jstr(a['text']).isNotEmpty) Text(jstr(a['text']), style: TextStyle(fontSize: 12, color: p.muted)),
                            Text(
                              '${_services.firstWhere((s) => s.$1 == jstr(a['service']), orElse: () => ('', jstr(a['service']))).$2} · ${jint(a['weeks'])} week${jint(a['weeks']) == 1 ? '' : 's'} · ${_rwf(a['price_rwf'])}',
                              style: TextStyle(fontSize: 11, color: p.muted),
                            ),
                            if (jmap(a['customer']).isNotEmpty)
                              Text(
                                ['Sent by ${jstr(jmap(a['customer'])['name'])}', if (jstr(jmap(a['customer'])['phone']).isNotEmpty) jstr(jmap(a['customer'])['phone'])].join(' · '),
                                style: TextStyle(fontSize: 11, color: p.muted),
                              ),
                            if (jstr(a['link']).isNotEmpty) Text(jstr(a['link']), style: TextStyle(fontSize: 11, color: p.faint)),
                            if (jstr(a['status']) == 'pending_review') ...[
                              const SizedBox(height: 6),
                              Wrap(spacing: 6, children: [
                                SmallButton('Approve', icon: Icons.check, primary: true, onPressed: () => _review(a, approve: true)),
                                SmallButton('Reject', icon: Icons.close, onPressed: () => _review(a, approve: false)),
                              ]),
                            ],
                          ]),
                        ),
                      ]),
                    ),
                ]),
              ),
            ),
            for (final (key, label) in _services)
              Builder(builder: (context) {
                final own = adverts.where((a) => jstr(a['service']) == key).toList();
                final live = own.where(_running).length;
                final shown = own.isNotEmpty ? own : jlist(defaults[key]);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: SectionCard(
                    title: label,
                    description: live > 0 ? '$live advert${live == 1 ? '' : 's'} showing now' : "Showing KitchenLink's own pictures",
                    action: SmallButton('Add', icon: Icons.add, onPressed: () => _edit(service: key)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final a in shown)
                        Padding(
                          key: Key('hero-advert-${jstr(a['id'])}'),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            _Picture(url: _absolute(jstr(a['image_url']))),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                                  Text(jstr(a['title']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text)),
                                  if (a['is_default'] == true)
                                    const ToneBadge('Default')
                                  else if (_running(a))
                                    const ToneBadge('Showing', tone: Tone.green)
                                  else
                                    ToneBadge(a['is_active'] == false ? 'Paused' : 'Not running now', tone: Tone.amber),
                                ]),
                                if (jstr(a['text']).isNotEmpty) Text(jstr(a['text']), style: TextStyle(fontSize: 12, color: p.muted)),
                                if (jstr(a['source']) == 'customer')
                                  Text(
                                    'Paid ${_rwf(a['paid_rwf'])}${jmap(a['customer']).isNotEmpty ? ' by ${jstr(jmap(a['customer'])['name'])}' : ''}',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.green.shade700),
                                  ),
                                if (jstr(a['link']).isNotEmpty || jstr(a['ends_at']).isNotEmpty)
                                  Text(
                                    [jstr(a['link']), if (jstr(a['starts_at']).isNotEmpty) 'from ${formatDate(a['starts_at'])}', if (jstr(a['ends_at']).isNotEmpty) 'until ${formatDate(a['ends_at'])}'].where((s) => s.isNotEmpty).join(' · '),
                                    style: TextStyle(fontSize: 11, color: p.faint),
                                  ),
                                if (a['is_default'] != true) ...[
                                  const SizedBox(height: 6),
                                  Wrap(spacing: 6, children: [
                                    SmallButton('Edit', icon: Icons.edit_outlined, onPressed: () => _edit(advert: a)),
                                    SmallButton('Delete', icon: Icons.delete_outline, ghost: true, onPressed: () => _delete(a)),
                                  ]),
                                ],
                              ]),
                            ),
                          ]),
                        ),
                    ]),
                  ),
                );
              }),
          ]);
        },
      ),
    ]);
  }

  /// A picture path as this device loads it (the default slides are paths on the site).
  String _absolute(String url) {
    if (url.isEmpty || url.startsWith('http') || url.startsWith('data:') || url.startsWith('blob:')) return url;
    final api = Uri.tryParse(session.client.baseUrl);
    if (api == null) return url;
    return api.replace(path: '', query: null, fragment: null).resolve(url).toString();
  }
}

class _Picture extends StatelessWidget {
  const _Picture({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final fallback = Container(width: 96, height: 60, color: p.stone100, child: Icon(Icons.campaign_outlined, color: p.faint));
    Widget image = fallback;
    if (url.startsWith('data:')) {
      final comma = url.indexOf(',');
      if (comma > 0) image = Image.memory(base64Decode(url.substring(comma + 1)), width: 96, height: 60, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback);
    } else if (url.startsWith('http')) {
      image = Image.network(url, width: 96, height: 60, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback);
    }
    return ClipRRect(borderRadius: BorderRadius.circular(10), child: image);
  }
}

/// Add or edit one advert: where it shows, picture, title and description; the rest under More details.
class _AdvertSheet extends StatefulWidget {
  const _AdvertSheet({this.advert, required this.service});
  final Json? advert;
  final String service;

  @override
  State<_AdvertSheet> createState() => _AdvertSheetState();
}

class _AdvertSheetState extends State<_AdvertSheet> with BusyState {
  Json? get a => widget.advert;
  late String service = jstr(a?['service']).isNotEmpty ? jstr(a!['service']) : widget.service;
  late final title = TextEditingController(text: jstr(a?['title']));
  late final text = TextEditingController(text: jstr(a?['text']));
  late final link = TextEditingController(text: jstr(a?['link']));
  late final order = TextEditingController(text: a == null ? '' : '${a!['sort_order'] ?? ''}');
  late bool active = a?['is_active'] != false;
  late String starts = jstr(a?['starts_at']).length >= 10 ? jstr(a!['starts_at']).substring(0, 10) : '';
  late String ends = jstr(a?['ends_at']).length >= 10 ? jstr(a!['ends_at']).substring(0, 10) : '';
  String? picture; // a new picture as a data: address

  @override
  void dispose() {
    for (final t in [title, text, link, order]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1000, imageQuality: 82);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final type = file.name.toLowerCase().endsWith('.png') ? 'png' : 'jpeg';
      if (mounted) setState(() => picture = 'data:image/$type;base64,${base64Encode(bytes)}');
    } catch (err) {
      if (mounted) setState(() => actionError = err);
    }
  }

  Future<void> submit() async {
    final api = context.read<AdminSession>().api;
    final body = <String, dynamic>{
      'service': service,
      'title': title.text.trim(),
      'text': text.text.trim(),
      'link': link.text.trim(),
      'is_active': active,
      'starts_at': starts.isEmpty ? null : starts,
      'ends_at': ends.isEmpty ? null : ends,
      if (order.text.trim().isNotEmpty) 'sort_order': int.tryParse(order.text.trim()) ?? 0,
      'image_url': ?picture,
    };
    final ok = await run(() => a != null ? api.updateHeroAdvert(jstr(a!['id']), body) : api.createHeroAdvert(body));
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final ready = title.text.trim().isNotEmpty && (a != null || picture != null);
    final shown = picture ?? jstr(a?['image_url']);
    return SheetScaffold(
      title: a == null ? 'New advert' : 'Edit “${jstr(a!['title'])}”',
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        BusyButton(label: 'Save', busy: busy, onPressed: ready ? submit : null),
      ],
      children: [
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: service,
          decoration: InputDecoration(labelText: trn('Where it shows')),
          items: [for (final (key, label) in _services) DropdownMenuItem(value: key, child: Text(label))],
          onChanged: (v) => setState(() => service = v ?? service),
        ),
        Row(children: [
          if (shown.isNotEmpty) ...[_Picture(url: shown.startsWith('/') ? _siteUrl(context, shown) : shown), const SizedBox(width: 12)],
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('hero-advert-picture'),
              onPressed: _pick,
              icon: const Icon(Icons.image_outlined),
              label: Text(shown.isEmpty ? 'Choose a picture' : 'Change the picture'),
            ),
          ),
        ]),
        TextField(controller: title, maxLength: 60, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Title'), hintText: trn('e.g. Fresh avocados this week'))),
        TextField(controller: text, maxLength: 160, minLines: 2, maxLines: 3, decoration: InputDecoration(labelText: trn('Description (under the picture)'), hintText: trn('One or two short sentences.'))),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('More details (optional)'),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: spaced([
            TextField(controller: link, decoration: InputDecoration(labelText: trn('Opens'), hintText: '/groceries', helperText: trn('A page of the site, like /groceries or /vendor/…, or an https:// address.'))),
            DateField(label: 'Starts', value: starts, onChanged: (d) => setState(() => starts = d)),
            DateField(label: 'Ends', value: ends, onChanged: (d) => setState(() => ends = d)),
            TextField(controller: order, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Order'), helperText: trn('Lower numbers show first.'))),
            SwitchListTile(contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => setState(() => active = v), title: const Text('Showing (untick to pause it)')),
          ]),
        ),
        if (actionError != null) ErrorNote(error: actionError),
      ],
    );
  }

  String _siteUrl(BuildContext context, String path) {
    final api = Uri.tryParse(context.read<AdminSession>().client.baseUrl);
    return api == null ? path : api.replace(path: '', query: null, fragment: null).resolve(path).toString();
  }
}
