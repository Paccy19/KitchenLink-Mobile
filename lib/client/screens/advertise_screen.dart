import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart' show Json;
import '../client_theme.dart';
import '../customer_api.dart';
import '../customer_session.dart';
import '../models.dart' show formatRwf;
import '../widgets/cards.dart';
import '../widgets/customer_auth_sheet.dart';
import '../widgets/market_ui.dart';

const _services = [
  ('food', 'Food (home page)'),
  ('grocery', 'Groceries'),
  ('marketplace', 'Marketplace'),
  ('taxi', 'Taxi'),
];
String _serviceLabel(String key) => _services.firstWhere((s) => s.$1 == key, orElse: () => (key, key)).$2;

const _statusLabel = {
  'pending_review': 'Waiting for approval',
  'awaiting_payment': 'Approved: pay to start',
  'payment_pending': 'Approve the payment on your phone',
  'running': 'Showing now',
  'paused': 'Paused by KitchenLink',
  'ended': 'Finished',
  'rejected': 'Not approved',
};

/// Advertise here (the website's AdvertisePage, `/advertise`): anyone with an
/// account sends a picture and a few words for a service's hero, where it
/// takes turns with the other adverts every 5 seconds. KitchenLink approves
/// it first; then they pay the server's price (RWF 3,000 a week) by mobile
/// money and it runs for the weeks paid. Only the server's `can_pay` /
/// `can_withdraw` decide the buttons.
class AdvertiseScreen extends StatefulWidget {
  const AdvertiseScreen({super.key, this.service = ''});

  /// The hero the "Advertise here" link was tapped in (food, grocery, taxi, marketplace).
  final String service;

  @override
  State<AdvertiseScreen> createState() => _AdvertiseScreenState();
}

class _AdvertiseScreenState extends State<AdvertiseScreen> {
  Json _terms = const {};
  List<Json>? _mine;
  String? _error;
  Timer? _poll;
  bool _loading = false;

  late String _service = _services.any((s) => s.$1 == widget.service) ? widget.service : 'marketplace';
  final _title = TextEditingController();
  final _text = TextEditingController();
  final _link = TextEditingController();
  int _weeks = 1;
  String _picture = '';
  bool _more = false;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _loadTerms();
    _loadMine();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _title.dispose();
    _text.dispose();
    _link.dispose();
    super.dispose();
  }

  String _s(Object? v) => v == null ? '' : '$v';
  int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  Future<void> _loadTerms() async {
    try {
      final terms = await context.read<CustomerApi>().advertTerms();
      if (mounted) setState(() => _terms = terms);
    } catch (_) {/* the price line just stays hidden */}
  }

  Future<void> _loadMine() async {
    if (!context.read<CustomerSession>().isSignedIn) return;
    _loading = true;
    try {
      final data = await context.read<CustomerApi>().myAdverts();
      if (!mounted) return;
      final list = [for (final a in (data['adverts'] is List ? data['adverts'] as List : const [])) if (a is Map) a.cast<String, dynamic>()];
      setState(() {
        _mine = list;
        _error = null;
      });
      // Every 4 s while a payment waits on the phone.
      _poll?.cancel();
      if (list.any((a) => a['status'] == 'payment_pending')) _poll = Timer(const Duration(seconds: 4), _loadMine);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      _loading = false;
    }
  }

  Future<void> _pick() async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1400, maxHeight: 1400, imageQuality: 75);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      // The server takes requests up to 1 MB.
      if (bytes.length > 700 * 1024) {
        if (mounted) showMarketSnack(context, 'This image is too large. Try another one.');
        return;
      }
      final type = file.name.toLowerCase().endsWith('.png') ? 'png' : 'jpeg';
      setState(() => _picture = 'data:image/$type;base64,${base64Encode(bytes)}');
    } catch (e) {
      if (mounted) showMarketSnack(context, '$e');
    }
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    try {
      await context.read<CustomerApi>().submitAdvert({
        'service': _service,
        'title': _title.text.trim(),
        'text': _text.text.trim(),
        'weeks': _weeks,
        if (_link.text.trim().isNotEmpty) 'link': _link.text.trim(),
        'image_base64': _picture,
      });
      if (!mounted) return;
      showMarketSnack(context, 'Sent. KitchenLink will check it and let you know.');
      _title.clear();
      _text.clear();
      _link.clear();
      setState(() {
        _picture = '';
        _weeks = 1;
      });
      await _loadMine();
    } catch (e) {
      if (mounted) showMarketSnack(context, '$e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _run(Future<Object?> Function() action, [String? done]) async {
    try {
      await action();
      if (mounted && done != null) showMarketSnack(context, done);
    } catch (e) {
      if (mounted) showMarketSnack(context, '$e');
    }
    await _loadMine();
  }

  Future<void> _pay(Json a) async {
    final session = context.read<CustomerSession>();
    final phone = TextEditingController(text: session.phone);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(sheet).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Pay for your advert', style: kText(18, weight: FontWeight.w800, color: K.gray900)),
            const SizedBox(height: 8),
            Text(
              'You pay ${formatRwf(_i(a['price_rwf']))} by Mobile Money for ${_i(a['weeks'])} week${_i(a['weeks']) == 1 ? '' : 's'}. It starts as soon as the payment arrives.',
              style: kText(13, color: K.stone500, height: 1.35),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              onChanged: (_) => setSheet(() {}),
              decoration: InputDecoration(labelText: trn('Mobile money number'), hintText: '07XXXXXXXX'),
            ),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(sheet, false), child: const Text('Back'))),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: phone.text.trim().length < 10 ? null : () => Navigator.pop(sheet, true),
                  child: const Text('Pay'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      final res = await context.read<CustomerApi>().payAdvert(_s(a['id']), phone.text.trim());
      if (mounted) {
        showMarketSnack(context, res['payment_status'] == 'paid' ? 'Paid. Your advert is showing now.' : 'Approve the payment on your phone.');
      }
      return res;
    });
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = context.watch<CustomerSession>().isSignedIn;
    // Signed in after the screen opened (sign-in sheet, or the session restored late): load my adverts.
    if (signedIn && _mine == null && _error == null && !_loading) {
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadMine();
      });
    }
    final week = _i(_terms['price_per_week_rwf']);
    return Scaffold(
      appBar: AppBar(title: const Text('Advertise here')),
      body: RefreshIndicator(
        onRefresh: _loadMine,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _intro(week),
            const SizedBox(height: 16),
            if (!signedIn)
              _signIn()
            else ...[
              _form(week),
              const SizedBox(height: 16),
              _myAdverts(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _intro(int week) => Container(
        key: const Key('advertise-intro'),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: K.brown900, borderRadius: BorderRadius.circular(24)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.campaign_outlined, size: 18, color: Color(0xFFF3C48F)),
            const SizedBox(width: 6),
            Text('Advertise here', style: kText(12, weight: FontWeight.w900, color: const Color(0xFFF3C48F))),
          ]),
          const SizedBox(height: 8),
          Text('Show your product to everyone who opens KitchenLink', style: kText(22, weight: FontWeight.w800, color: Colors.white, height: 1.2)),
          const SizedBox(height: 8),
          Text(
            'Your picture and a few words show at the top of Food, Groceries, the Marketplace or Taxi, taking turns with the other adverts every 5 seconds.',
            style: kText(13, color: Colors.white.withValues(alpha: 0.8), height: 1.4),
          ),
          if (week > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
              child: Text('${formatRwf(week)} a week', key: const Key('advert-price'), style: kText(14, weight: FontWeight.w900, color: Colors.white)),
            ),
          ],
          const SizedBox(height: 12),
          for (final (step, more) in const [
            ('1. Send your advert.', 'A picture, a title and a few words.'),
            ('2. KitchenLink checks it.', 'You get a message when it is approved.'),
            ('3. Pay by mobile money.', 'It shows at once, for the weeks you paid.'),
          ])
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(step, style: kText(13, weight: FontWeight.w900, color: Colors.white)),
                Text(more, style: kText(13, color: Colors.white.withValues(alpha: 0.85))),
              ]),
            ),
        ]),
      );

  Widget _signIn() => _card(
        Column(children: [
          Text('Sign in to advertise', style: kText(16, weight: FontWeight.w800, color: K.gray900)),
          const SizedBox(height: 4),
          Text('Your adverts and payments are kept in your account.', textAlign: TextAlign.center, style: kText(13, color: K.stone500)),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => showCustomerSignIn(context),
            icon: const Icon(Icons.login, size: 18),
            label: const Text('Sign in'),
          ),
        ]),
      );

  Widget _card(Widget child, {Key? key}) => Container(
        key: key,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: K.surface, borderRadius: BorderRadius.circular(22), border: Border.all(color: K.stone200)),
        child: child,
      );

  Widget _form(int week) {
    final maxWeeks = _i(_terms['max_weeks']) > 0 ? _i(_terms['max_weeks']) : 12;
    final ready = _picture.isNotEmpty && _title.text.trim().isNotEmpty && !_sending;
    return _card(
      key: const Key('advert-form'),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Your advert', style: kText(17, weight: FontWeight.w800, color: K.gray900)),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _service,
          decoration: InputDecoration(labelText: trn('Where it shows')),
          items: [for (final (key, label) in _services) DropdownMenuItem(value: key, child: Text(label))],
          onChanged: (v) => setState(() => _service = v ?? _service),
        ),
        const SizedBox(height: 12),
        InkWell(
          key: const Key('advert-picture'),
          onTap: _pick,
          borderRadius: BorderRadius.circular(18),
          child: _picture.isEmpty
              ? Container(
                  height: 120,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: K.stone300, width: 1.5)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.add_photo_alternate_outlined, color: K.stone500),
                    const SizedBox(width: 8),
                    Text('Add a picture', style: kText(14, weight: FontWeight.w700, color: K.stone500)),
                  ]),
                )
              : ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.memory(base64Decode(_picture.split(',').last), height: 160, fit: BoxFit.cover),
                ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _title,
          maxLength: 60,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: trn('Title'), hintText: trn('Handmade baskets'), counterText: ''),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _text,
          maxLength: 160,
          decoration: InputDecoration(labelText: trn('A few words under it'), hintText: trn('Woven in Huye. Delivered in Kigali.'), counterText: ''),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text('How many weeks', style: kText(14, weight: FontWeight.w700, color: K.gray900))),
          IconButton(key: const Key('advert-weeks-less'), onPressed: _weeks > 1 ? () => setState(() => _weeks--) : null, icon: const Icon(Icons.remove_circle_outline)),
          Text('$_weeks', key: const Key('advert-weeks'), style: kText(16, weight: FontWeight.w800, color: K.gray900)),
          IconButton(key: const Key('advert-weeks-more'), onPressed: _weeks < maxWeeks ? () => setState(() => _weeks++) : null, icon: const Icon(Icons.add_circle_outline)),
        ]),
        if (week > 0) Text('${formatRwf(week)} a week. You see the total before you pay.', style: kText(12, color: K.stone500)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() => _more = !_more),
            child: Text(_more ? 'Fewer details' : 'More details (optional)'),
          ),
        ),
        if (_more)
          TextField(
            controller: _link,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: trn('Opens when tapped'),
              hintText: '/vendor/… or https://…',
              helperText: trn('Your shop or product page on KitchenLink, or your own https:// site.'),
              helperMaxLines: 2,
              counterText: '',
            ),
          ),
        const SizedBox(height: 12),
        FilledButton(
          key: const Key('advert-send'),
          onPressed: ready ? _send : null,
          child: Text(_sending ? '…' : 'Send for approval'),
        ),
      ]),
    );
  }

  Widget _myAdverts() {
    final mine = _mine;
    return _card(
      key: const Key('my-adverts'),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('My adverts', style: kText(17, weight: FontWeight.w800, color: K.gray900)),
        const SizedBox(height: 8),
        if (_error != null && mine == null)
          Text(_error!, style: kText(13, color: K.rose600))
        else if (mine == null)
          const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
        else if (mine.isEmpty)
          Text('Nothing yet. Your adverts show here with where they stand.', style: kText(13, color: K.stone500))
        else
          for (final a in mine) _advert(a),
      ]),
    );
  }

  Widget _advert(Json a) {
    final status = _s(a['status']);
    final api = context.read<CustomerApi>();
    final weeks = _i(a['weeks']);
    final ends = DateTime.tryParse(_s(a['ends_at']))?.toLocal();
    return Container(
      key: Key('advert-${a['id']}'),
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: K.stone200)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(width: 72, height: 72, child: NetImage(url: api.media(_s(a['image_url'])), aspect: 1, fallback: Icon(Icons.campaign_outlined, color: K.stone300))),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_s(a['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: kText(14, weight: FontWeight.w800, color: K.gray900)),
                Text('${tr(_serviceLabel(_s(a['service'])))} · $weeks week${weeks == 1 ? '' : 's'} · ${formatRwf(_i(a['price_rwf']))}', style: kText(12, color: K.stone500)),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: switch (status) { 'running' => K.forest600, 'rejected' => K.rose600.withValues(alpha: 0.12), 'awaiting_payment' => K.forest600.withValues(alpha: 0.14), _ => K.stone100 },
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    _statusLabel[status] ?? status,
                    style: kText(11, weight: FontWeight.w900, color: switch (status) { 'running' => Colors.white, 'rejected' => K.rose600, _ => K.gray900 }),
                  ),
                ),
                if (status == 'running' && ends != null) ...[
                  const SizedBox(height: 4),
                  Text('Until ${ends.day}/${ends.month}/${ends.year}', style: kText(12, color: K.stone500)),
                ],
                if (status == 'rejected' && _s(a['reject_reason']).isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(_s(a['reject_reason']), style: kText(12, color: K.rose600)),
                ],
              ]),
            ),
          ]),
        ),
        if (a['can_pay'] == true || a['can_withdraw'] == true || status == 'payment_pending')
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              if (a['can_pay'] == true)
                FilledButton.icon(
                  key: Key('advert-pay-${a['id']}'),
                  onPressed: () => _pay(a),
                  icon: const Icon(Icons.smartphone, size: 16),
                  label: Text('Pay ${formatRwf(_i(a['price_rwf']))}'),
                ),
              if (status == 'payment_pending')
                OutlinedButton(
                  onPressed: () => _run(() => api.checkAdvertPayment(_s(a['id']))),
                  child: const Text('I approved it: check again'),
                ),
              if (a['can_withdraw'] == true)
                OutlinedButton(
                  key: Key('advert-cancel-${a['id']}'),
                  onPressed: () async {
                    final yes = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(
                        title: const Text('Cancel this advert?'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Back')),
                          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Cancel this advert')),
                        ],
                      ),
                    );
                    if (yes == true) await _run(() => api.withdrawAdvert(_s(a['id'])), 'Cancelled.');
                  },
                  child: const Text('Cancel this advert'),
                ),
            ]),
          ),
      ]),
    );
  }
}
