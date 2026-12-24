import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import '../../api/api_client.dart' show Json;
import '../client_theme.dart';
import '../customer_api.dart';
import '../market_nav.dart';
import '../widgets/cards.dart';
import '../widgets/market_ui.dart';

class HostDashboardScreen extends StatefulWidget {
  const HostDashboardScreen({super.key});

  @override
  State<HostDashboardScreen> createState() => _HostDashboardScreenState();
}

class _HostDashboardScreenState extends State<HostDashboardScreen> {
  final _name = TextEditingController();
  final _location = TextEditingController();
  final _experience = TextEditingController();
  final _accountName = TextEditingController();
  final _accountNumber = TextEditingController();
  final _search = TextEditingController();
  final _referralPercent = TextEditingController(text: '10');
  final _eventTitle = TextEditingController();
  final _eventDescription = TextEditingController();
  final _attendance = TextEditingController();
  final _withdrawalAmount = TextEditingController();

  Json? _host;
  Json _summary = const {};
  List<Json> _partners = [];
  List<Json> _events = [];
  List<Json> _earnings = [];
  List<Json> _referrals = [];
  List<Json> _withdrawals = [];
  List<Json> _vendors = [];
  DateTime? _eventDate;
  String? _error;
  bool _busy = false;
  bool _loading = true;
  // Redraws once a minute so "time left" on each code stays right.
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _load();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _name.dispose();
    _location.dispose();
    _experience.dispose();
    _accountName.dispose();
    _accountNumber.dispose();
    _search.dispose();
    _referralPercent.dispose();
    _eventTitle.dispose();
    _eventDescription.dispose();
    _attendance.dispose();
    _withdrawalAmount.dispose();
    super.dispose();
  }

  List<Json> _items(Json data, String key) {
    final value = data[key];
    if (value is! List) return [];
    return value
        .whereType<Map>()
        .map((item) => item.cast<String, dynamic>())
        .toList();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await context.read<CustomerApi>().hostMe();
      final host = result['host'] is Map
          ? (result['host'] as Map).cast<String, dynamic>()
          : null;
      if (!mounted) return;
      setState(() {
        _host = host;
        if (host != null && _name.text.isEmpty)
          _name.text = (host['name'] ?? '').toString();
      });
      if (host == null || host['status'] != 'approved') return;

      final api = context.read<CustomerApi>();
      final results = await Future.wait([
        api.hostPartners(),
        api.hostEvents(),
        api.hostEarnings(),
        api.hostReferrals(),
        api.hostWithdrawals(),
      ]);
      if (!mounted) return;
      setState(() {
        _partners = _items(results[0], 'partnerships');
        _events = _items(results[1], 'events');
        _earnings = _items(results[2], 'earnings');
        _summary = results[2]['summary'] is Map
            ? (results[2]['summary'] as Map).cast<String, dynamic>()
            : const {};
        _referrals = _items(results[3], 'codes');
        _withdrawals = _items(results[4], 'withdrawals');
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _apply() async {
    if (_name.text.trim().length < 2) {
      setState(() => _error = 'Enter your full name.');
      return;
    }
    await _run(() async {
      await context.read<CustomerApi>().applyHost({
        'name': _name.text.trim(),
        'location': _location.text.trim(),
        'experience': _experience.text.trim(),
        'payout_details': {
          'method': 'mobile_money',
          'account_name': _accountName.text.trim(),
          'account_number': _accountNumber.text.trim(),
        },
      });
      await _load();
    });
  }

  Future<void> _searchVendors() async {
    if (_search.text.trim().length < 2) {
      setState(() => _error = 'Enter at least two characters to search.');
      return;
    }
    await _run(() async {
      // Kitchens, grocery shops and Marketplace shops: hosts work with all of them.
      final result = await context.read<CustomerApi>().searchHostBusinesses(_search.text.trim());
      final taken = _partners
          .where((p) => const ['active', 'pending_host', 'pending_vendor'].contains(p['status']))
          .map((p) => '${p['vendor_id']}')
          .toSet();
      setState(() => _vendors = _items(result, 'businesses').where((v) => !taken.contains('${v['id']}')).toList());
    });
  }

  Future<void> _requestPartner(Json vendor) async {
    final percent = int.tryParse(_referralPercent.text.trim());
    if (percent == null || percent < 0 || percent > 100) {
      setState(() => _error = 'Enter a referral percentage from 0 to 100.');
      return;
    }
    await _run(() async {
      await context.read<CustomerApi>().requestHostPartner(
        (vendor['id'] ?? '').toString(),
        {
          'referral_type': 'percent',
          'referral_amount': percent,
          'event_type': 'none',
        },
      );
      _search.clear();
      setState(() => _vendors = []);
      await _load();
      if (mounted) showMarketSnack(context, 'Request sent to ${(vendor['name'] ?? 'the restaurant')}.');
    });
  }

  Future<void> _acceptPartner(String id) async {
    await _run(() async {
      await context.read<CustomerApi>().acceptHostPartner(id);
      await _load();
    });
  }

  Future<void> _declinePartner(Json partner) async {
    final name = _vendorName(partner, 'this restaurant');
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Decline $name?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Decline')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await _run(() async {
      await context.read<CustomerApi>().declineHostPartner((partner['id'] ?? '').toString());
      await _load();
    });
  }

  Future<void> _generateCode(Json partner) async {
    await _run(() async {
      final result = await context.read<CustomerApi>().generateHostReferral({
        'vendor_id': partner['vendor_id'],
        'partnership_id': partner['id'],
      });
      if ((result['code'] ?? '').toString().isEmpty) throw StateError('The code was not created. Please try again.');
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('New code for ${_vendorName(partner, 'this restaurant')}. It works for 24 hours.')),
        ));
      }
    });
  }

  String _vendorName(Json item, [String fallback = 'Restaurant']) {
    final name = (item['vendor_name'] ?? '').toString();
    return name.isEmpty ? fallback : name;
  }

  String _terms(Object? raw) {
    final terms = raw is Map ? raw : const {};
    if (terms['referral_type'] == 'fixed') return '${terms['referral_amount'] ?? 0} RWF ${tr('per order')}';
    return '${terms['referral_amount'] ?? 0}% ${tr('of each order')}';
  }

  /// "5h 12m left", or null once the code has expired.
  String? _timeLeft(Object? expiresAt) {
    final at = DateTime.tryParse((expiresAt ?? '').toString());
    if (at == null) return null;
    final left = at.difference(DateTime.now());
    if (left.inMinutes <= 0) return null;
    final hours = left.inHours;
    final minutes = left.inMinutes % 60;
    return hours > 0 ? '${hours}h ${minutes}m left' : '${minutes}m left';
  }

  String _shareText(Json code) =>
      'Order from ${_vendorName(code, 'this restaurant')} on KitchenLink and enter my host code ${code['code']} at checkout.';

  Future<void> _copyCode(Json code) async {
    await Clipboard.setData(ClipboardData(text: (code['code'] ?? '').toString()));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Code copied.'))));
  }

  Future<void> _shareCode(Json code, {required bool whatsapp}) async {
    final text = _shareText(code);
    final uri = whatsapp
        ? Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}')
        : Uri.parse('sms:?body=${Uri.encodeComponent(text)}');
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok) await _copyCode(code);
  }

  Widget _codeCard(Json code) {
    final value = (code['code'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: K.stone100, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(
              value.isNotEmpty ? value : '${code['code_prefix'] ?? ''}••••',
              style: kText(19, weight: w900).copyWith(letterSpacing: 3, fontFamily: 'monospace'),
            ),
          ),
          if (value.isNotEmpty) ...[
            IconButton(tooltip: tr('Copy code'), onPressed: () => _copyCode(code), icon: const Icon(Icons.copy_rounded, size: 20)),
            IconButton(tooltip: tr('Share on WhatsApp'), onPressed: () => _shareCode(code, whatsapp: true), icon: const Icon(Icons.chat_rounded, size: 20)),
            IconButton(tooltip: tr('Share by SMS'), onPressed: () => _shareCode(code, whatsapp: false), icon: const Icon(Icons.sms_outlined, size: 20)),
          ],
        ]),
        Text(
          '${_vendorName(code)} · ${_timeLeft(code['expires_at']) ?? ''} · used ${code['redemption_count'] ?? 0} times',
          style: kText(11.5, color: K.stone500),
        ),
      ]),
    );
  }

  Future<void> _chooseEventDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _eventDate ?? now.add(const Duration(days: 1)),
      firstDate: now.add(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 16, minute: 0),
    );
    if (time == null || !mounted) return;
    setState(
      () => _eventDate = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _proposeEvent(String vendorId) async {
    if (_eventTitle.text.trim().isEmpty) {
      setState(() => _error = 'Enter an event title.');
      return;
    }
    if (_eventDate == null) {
      setState(() => _error = 'Choose a future date and time for the event.');
      return;
    }
    final attendance = int.tryParse(_attendance.text.trim());
    if (attendance == null || attendance < 1) {
      setState(() => _error = 'Enter a positive expected attendance.');
      return;
    }
    await _run(() async {
      await context.read<CustomerApi>().proposeHostEvent({
        'vendor_id': vendorId,
        'title': _eventTitle.text.trim(),
        'description': _eventDescription.text.trim(),
        'scheduled_for': DateTime.utc(
          _eventDate!.year,
          _eventDate!.month,
          _eventDate!.day,
          _eventDate!.hour - 2,
          _eventDate!.minute,
        ).toIso8601String(),
        'expected_attendance': attendance,
      });
      _eventTitle.clear();
      _eventDescription.clear();
      _attendance.clear();
      setState(() => _eventDate = null);
      await _load();
      if (mounted) showMarketSnack(context, 'Event sent to the restaurant.');
    });
  }

  Future<void> _requestPayout() async {
    final amount = int.tryParse(_withdrawalAmount.text.trim());
    if (amount == null || amount < 1) {
      setState(() => _error = 'Enter a valid whole-RWF amount.');
      return;
    }
    await _run(() async {
      await context.read<CustomerApi>().requestHostWithdrawal({
        'amount_rwf': amount,
      });
      _withdrawalAmount.clear();
      await _load();
      if (mounted) showMarketSnack(context, 'Payout requested.');
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    int lines = 1,
    String? hint,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(label),
        TextField(
          controller: controller,
          maxLines: lines,
          keyboardType: label.toLowerCase().contains('number')
              ? TextInputType.phone
              : label.toLowerCase().contains('percentage')
              ? TextInputType.number
              : TextInputType.text,
          decoration: marketInput(hint ?? label),
        ),
      ],
    ),
  );

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: kText(16, weight: w900)),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );

  String _label(Object? value) => (value ?? '').toString().replaceAll('_', ' ');

  @override
  Widget build(BuildContext context) {
    final host = _host;
    final status = (host?['status'] ?? '').toString();
    final activeVendorIds = _partners
        .where((partner) => partner['status'] == 'active')
        .map((partner) => (partner['vendor_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toList();
    final selectedVendorId =
        _selectedVendorId != null && activeVendorIds.contains(_selectedVendorId)
        ? _selectedVendorId
        : activeVendorIds.isEmpty
        ? null
        : activeVendorIds.first;
    return MarketPage(
      title: 'KitchenLink Host',
      subtitle: host?['name']?.toString(),
      actions: [
        IconButton(
          tooltip: 'My profile and workspaces',
          onPressed: () => MarketNav.profile(context),
          icon: const Icon(Icons.person_outline),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) ...[
                  Notice(_error!, icon: Icons.error_outline),
                  const SizedBox(height: 10),
                ],
                if (host == null) ...[
                  _section('Become a Host', [
                    Text(
                      'Apply using the customer account linked to your verified phone. Host access begins after review.',
                      style: kText(12, color: K.stone500),
                    ),
                    _field('Full name', _name),
                    _field('Location', _location),
                    _field('Experience', _experience, lines: 3),
                    _field('Payout account name', _accountName),
                    _field('Mobile money number', _accountNumber),
                    const SizedBox(height: 12),
                    GradientButton(
                      label: _busy ? 'Submitting…' : 'Submit application',
                      onTap: _busy ? null : _apply,
                    ),
                  ]),
                ] else if (status != 'approved') ...[
                  _section('Application status', [
                    Text(
                      'Status: ${_label(status)}',
                      style: kText(14, weight: w900),
                    ),
                    if ((host['rejection_reason'] ?? '').toString().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          host['rejection_reason'].toString(),
                          style: kText(12, color: K.stone600),
                        ),
                      ),
                    Text(
                      'Your existing customer and other workspaces are unaffected.',
                      style: kText(12, color: K.stone500),
                    ),
                  ]),
                ] else
                  ..._approved(context, activeVendorIds, selectedVendorId),
              ],
            ),
    );
  }

  String? _selectedVendorId;
  String _tab = 'overview';
  String _earningFilter = 'all';
  int _earningsShown = 15;

  static const _tabs = [
    ('overview', 'Overview', Icons.dashboard_outlined),
    ('restaurants', 'Businesses', Icons.storefront_outlined),
    ('codes', 'Codes', Icons.confirmation_number_outlined),
    ('events', 'Events', Icons.event_outlined),
    ('money', 'Money', Icons.account_balance_wallet_outlined),
  ];
  static const _partnerStatus = {
    'pending_host': 'Invited you',
    'pending_vendor': 'Waiting for the restaurant',
    'active': 'Active',
    'rejected': 'Declined',
    'cancelled': 'Ended',
    'suspended': 'Paused',
  };
  static const _eventStatus = {
    'proposed': 'Sent',
    'pending_restaurant_approval': 'Waiting for the restaurant',
    'approved': 'Approved',
    'scheduled': 'Scheduled',
    'completed_pending_verification': 'Done · being checked',
    'verified': 'Verified · paid to you',
    'cancelled': 'Cancelled',
    'disputed': 'Under review',
  };
  static const _upcoming = ['proposed', 'pending_restaurant_approval', 'approved', 'scheduled'];
  static const _earningSource = {'customer_referral': 'Customer you sent', 'event_hosting': 'Event you hosted', 'event_attendance': 'Event guests'};
  static const _earningStatus = {
    'pending': 'Waiting for the order to finish',
    'approved': 'Approved',
    'available': 'Ready to withdraw',
    'paid': 'Paid',
    'reversed': 'Reversed (refund)',
    'disputed': 'Under review',
  };
  static const _withdrawalStatus = {'processing': 'Being paid', 'completed': 'Paid', 'failed': 'Failed'};

  static int _n(Object? v) => v is num ? v.round() : int.tryParse('$v') ?? 0;
  static String _rwf(Object? v) => 'RWF ${_n(v).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';
  static List<Json> _counted(Iterable<Json> rows) => rows.where((e) => e['status'] != 'reversed').toList();
  static int _sum(Iterable<Json> rows) => _counted(rows).fold(0, (t, e) => t + _n(e['amount_rwf']));
  static const _monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  // Dates in Rwanda time (UTC+2), e.g. "18 Dec 2026".
  static String _date(Object? v, {bool time = false}) {
    final d = DateTime.tryParse('${v ?? ''}')?.toUtc().add(const Duration(hours: 2));
    if (d == null) return '';
    final day = '${d.day} ${_monthNames[d.month - 1]} ${d.year}';
    return time ? '$day, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}' : day;
  }

  static String _month(Object? v) {
    final d = DateTime.tryParse('${v ?? ''}')?.toUtc().add(const Duration(hours: 2));
    return d == null ? '' : '${d.year}-${d.month}';
  }

  bool _live(Json code) => code['status'] == 'active' && _timeLeft(code['expires_at']) != null;

  Widget _stat(String label, String value) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: K.surface, border: Border.all(color: K.stone200), borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: kText(11.5, color: K.stone500)),
          const SizedBox(height: 4),
          Text(value, style: kText(18, weight: w900)),
        ]),
      );

  Widget _stats(List<(String, String)> items) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth >= 600 ? 4 : 2;
          final w = (box.maxWidth - (cols - 1) * 10) / cols;
          return Wrap(spacing: 10, runSpacing: 10, children: [for (final i in items) SizedBox(width: w, child: _stat(i.$1, i.$2))]);
        }),
      );

  Widget _rowBox(Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: K.stone100, borderRadius: BorderRadius.circular(14)),
        child: child,
      );

  Widget _note(String text, {bool warn = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Notice(text, tone: warn ? NoticeTone.warning : NoticeTone.info),
      );

  Widget _link(String label, VoidCallback onTap) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton(onPressed: onTap, child: Text(label, style: kText(13, weight: FontWeight.w800, color: K.brown700))),
      );

  Widget _eventRow(Json e) => _rowBox(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${e['title'] ?? 'Host event'}', style: kText(13, weight: FontWeight.w800), overflow: TextOverflow.ellipsis)),
          Pill(_eventStatus['${e['status']}'] ?? _label(e['status']), background: const Color(0xFFFEF3C7), foreground: const Color(0xFF92400E)),
        ]),
        const SizedBox(height: 2),
        Text(
          '${_vendorName(e)} · ${_date(e['scheduled_for'], time: true)} · ${e['actual_attendance'] != null ? '${e['actual_attendance']} of ${e['expected_attendance']} guests came' : '${e['expected_attendance'] ?? 0} guests expected'}',
          style: kText(11.5, color: K.stone500),
        ),
      ]));

  Widget _earningRow(Json e, {bool detail = false}) => _rowBox(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${_earningSource['${e['source_type']}'] ?? 'Earning'} · ${e['business_name'] ?? ''}', style: kText(12.5), overflow: TextOverflow.ellipsis)),
          Text(
            _rwf(e['amount_rwf']),
            style: kText(12.5, weight: w900, color: e['status'] == 'reversed' ? K.stone400 : null).copyWith(decoration: e['status'] == 'reversed' ? TextDecoration.lineThrough : null),
          ),
        ]),
        if (detail)
          Text(
            '${_date(e['created_at'])} · ${e['waiting_for_business'] == true ? 'Waiting for the restaurant' : (_earningStatus['${e['status']}'] ?? _label(e['status']))}',
            style: kText(11.5, color: K.stone500),
          ),
      ]));

  /// The website's host page for an approved host: five tabs.
  List<Widget> _approved(BuildContext context, List<String> activeVendorIds, String? selectedVendorId) {
    final host = _host!;
    final active = _partners.where((p) => p['status'] == 'active').toList();
    final invitations = _partners.where((p) => p['status'] == 'pending_host').toList();
    final others = _partners.where((p) => p['status'] != 'active' && p['status'] != 'pending_host').toList();
    final liveCodes = _referrals.where(_live).toList();
    final oldCodes = _referrals.where((c) => !_live(c)).take(10).toList();
    final referralEarnings = _earnings.where((e) => e['source_type'] == 'customer_referral').toList();
    final eventEarnings = _earnings.where((e) => e['source_type'] != 'customer_referral').toList();
    final thisMonth = _month(DateTime.now().toUtc().toIso8601String());
    final earnedThisMonth = _sum(_earnings.where((e) => e['created_at'] != null && _month(e['created_at']) == thisMonth));
    final customersSent = _counted(referralEarnings).length;
    final codeUses = _referrals.fold<int>(0, (t, c) => t + _n(c['redemption_count']));
    final upcoming = _events.where((e) => _upcoming.contains(e['status'])).toList()
      ..sort((a, b) => '${a['scheduled_for']}'.compareTo('${b['scheduled_for']}'));
    final past = _events.where((e) => !_upcoming.contains(e['status'])).toList();
    final nextEvent = upcoming.where((e) => (DateTime.tryParse('${e['scheduled_for']}')?.isAfter(DateTime.now()) ?? false)).firstOrNull;
    ({int earned, int customers, Json? liveCode}) statsFor(Object? vendorId) {
      final rows = _earnings.where((e) => '${e['business_id']}' == '$vendorId');
      return (
        earned: _sum(rows),
        customers: _counted(rows.where((e) => e['source_type'] == 'customer_referral')).length,
        liveCode: liveCodes.where((c) => '${c['vendor_id']}' == '$vendorId').firstOrNull,
      );
    }

    final best = [for (final p in active) (partner: p, stats: statsFor(p['vendor_id']))].where((r) => r.stats.earned > 0).toList()
      ..sort((a, b) => b.stats.earned.compareTo(a.stats.earned));
    final steps = [
      (done: active.isNotEmpty, label: 'Partner with a restaurant or shop', tab: 'restaurants'),
      (done: _referrals.isNotEmpty, label: 'Get a code', tab: 'restaurants'),
      (done: codeUses > 0, label: 'Share it: a customer orders with your code', tab: 'codes'),
      (done: _withdrawals.isNotEmpty, label: 'Withdraw what you earned', tab: 'money'),
    ];
    final available = _n(_summary['available_rwf']);
    final waiting = _n(_summary['pending_rwf']) + _n(_summary['awaiting_business_rwf']);
    final recovery = _n(_summary['recovery_due_rwf']);
    void open(String tab) => setState(() => _tab = tab);

    final invitationsBox = invitations.isEmpty
        ? const SizedBox.shrink()
        : _section('Invitations', [
            for (final partner in invitations)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: Text('${_vendorName(partner, 'A restaurant')} ${tr('wants you as a host')} · ${_terms(partner['terms'])}', style: kText(12.5))),
                  TextButton(onPressed: _busy ? null : () => _acceptPartner('${partner['id'] ?? ''}'), child: Text('Accept', style: kText(12, weight: FontWeight.w800, color: const Color(0xFF15803D)))),
                  TextButton(onPressed: _busy ? null : () => _declinePartner(partner), child: Text('Decline', style: kText(12, weight: FontWeight.w800, color: K.red500))),
                ]),
              ),
          ]);

    final tabs = SizedBox(
      height: 44,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        for (final t in _tabs)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              avatar: Icon(t.$3, size: 18, color: _tab == t.$1 ? K.onStrong : K.stone600),
              label: Text(
                '${t.$2}${t.$1 == 'restaurants' && invitations.isNotEmpty ? ' · ${invitations.length}' : t.$1 == 'codes' && liveCodes.isNotEmpty ? ' · ${liveCodes.length}' : ''}',
              ),
              selected: _tab == t.$1,
              showCheckmark: false,
              selectedColor: K.strong,
              labelStyle: kText(13, weight: FontWeight.w800, color: _tab == t.$1 ? K.onStrong : K.gray900),
              onSelected: (_) => open(t.$1),
            ),
          ),
      ]),
    );

    final header = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('HOST', style: kText(11, weight: FontWeight.w800, color: K.brown700).copyWith(letterSpacing: 2)),
            Text('${host['name'] ?? ''}', style: kDisplay(26), overflow: TextOverflow.ellipsis),
            Text(
              [if ('${host['location'] ?? ''}'.isNotEmpty) '${host['location']}', if (host['approved_at'] != null) 'Host since ${_date(host['approved_at'])}'].join(' · '),
              style: kText(12, color: K.stone500),
            ),
          ]),
        ),
        TextButton(onPressed: () => MarketNav.myAccounts(context), child: const Text('My accounts')),
      ]),
    );

    final List<Widget> body;
    switch (_tab) {
      case 'restaurants':
        body = [
          invitationsBox,
          _section('My restaurants and shops', [
            Text('Get a code for a restaurant and share it. A code works for 24 hours and for many customers.', style: kText(12, color: K.stone500)),
            const SizedBox(height: 8),
            if (active.isEmpty) Text('No active restaurants yet. Find one below.', style: kText(12, color: K.stone500)),
            for (final partner in active)
              Builder(builder: (_) {
                final st = statsFor(partner['vendor_id']);
                return _rowBox(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text('${_vendorName(partner)} · ${partner['vendor_kind'] ?? 'Kitchen'} · ${_terms(partner['terms'])}', style: kText(12.5, weight: FontWeight.w800))),
                    TextButton(onPressed: _busy ? null : () => _generateCode(partner), child: Text('Get a code', style: kText(12, weight: FontWeight.w800, color: K.brown700))),
                  ]),
                  Text(
                    [
                      '${_rwf(st.earned)} earned · ${st.customers} customers',
                      if (partner['start_at'] != null) 'Partner since ${_date(partner['start_at'])}',
                      if (st.liveCode != null) 'Code ${st.liveCode!['code'] ?? st.liveCode!['code_prefix']} working',
                    ].join(' · '),
                    style: kText(11.5, color: K.stone500),
                  ),
                ]));
              }),
            for (final partner in others)
              _rowBox(Text('${_vendorName(partner)} · ${_partnerStatus['${partner['status']}'] ?? _label(partner['status'])}', style: kText(12.5, color: K.stone600))),
          ]),
          _section('Find a restaurant or shop', [
            Text('Ask a restaurant or shop to work with you. It sees the share you ask for and accepts or declines.', style: kText(12, color: K.stone500)),
            const SizedBox(height: 8),
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _busy ? null : _searchVendors(),
              decoration: marketInput('Find a restaurant or shop').copyWith(
                suffixIcon: IconButton(tooltip: tr('Search'), onPressed: _busy ? null : _searchVendors, icon: const Icon(Icons.search)),
              ),
            ),
            if (_vendors.isNotEmpty) ...[
              _field('Share you ask for (%)', _referralPercent, hint: '10'),
              const SizedBox(height: 6),
              for (final vendor in _vendors)
                _rowBox(Row(children: [
                  Expanded(child: Text('${vendor['name'] ?? 'Restaurant'} · ${vendor['kind'] ?? ''}', style: kText(12.5))),
                  TextButton(onPressed: _busy ? null : () => _requestPartner(vendor), child: Text('Ask to partner', style: kText(12, weight: FontWeight.w800, color: K.brown700))),
                ])),
            ],
          ]),
        ];
      case 'codes':
        body = [
          _stats([('Working codes', '${liveCodes.length}'), ('Times your codes were used', '$codeUses')]),
          _section('My codes', [
            Text('Customers enter your code at checkout. It does not change their price.', style: kText(12, color: K.stone500)),
            const SizedBox(height: 8),
            if (liveCodes.isEmpty) Text('No working codes. Press “Get a code” next to a restaurant.', style: kText(12, color: K.stone500)),
            for (final code in liveCodes) _codeCard(code),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final partner in active.where((p) => statsFor(p['vendor_id']).liveCode == null))
                OutlinedButton(onPressed: _busy ? null : () => _generateCode(partner), child: Text('${tr('Get a code')} · ${_vendorName(partner)}')),
            ]),
            if (oldCodes.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Old codes', style: kText(12.5, color: K.stone500)),
                children: [
                  for (final code in oldCodes)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${'${code['code'] ?? ''}'.isNotEmpty ? code['code'] : '${code['code_prefix'] ?? ''}••••'} · ${_vendorName(code)} · used ${code['redemption_count'] ?? 0} times',
                        style: kText(11.5, color: K.stone500),
                      ),
                    ),
                ],
              ),
          ]),
        ];
      case 'events':
        body = [
          _section('Plan an event', [
            Text('Events are paid on their own, after the restaurant and KitchenLink confirm them.', style: kText(12, color: K.stone500)),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: selectedVendorId,
              decoration: marketInput('Choose a restaurant'),
              items: [
                for (final id in activeVendorIds)
                  DropdownMenuItem(value: id, child: Text(_vendorName(_partners.firstWhere((p) => '${p['vendor_id'] ?? ''}' == id, orElse: () => const {})))),
              ],
              onChanged: (value) => setState(() => _selectedVendorId = value),
            ),
            _field('Event name', _eventTitle),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _chooseEventDate,
              icon: const Icon(Icons.event_outlined),
              label: Text(_eventDate == null ? 'Choose event date and time' : _date(_eventDate!.subtract(const Duration(hours: 2)).toIso8601String(), time: true)),
            ),
            _field('Expected guests', _attendance),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('More details', style: kText(13, weight: FontWeight.w800, color: K.brown700)),
              children: [_field('What is the event about?', _eventDescription, lines: 2)],
            ),
            const SizedBox(height: 8),
            GradientButton(
              label: _busy ? 'Sending…' : 'Send to the restaurant',
              onTap: _busy || selectedVendorId == null ? null : () => _proposeEvent(selectedVendorId),
            ),
            if (active.isEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Partner with a restaurant first.', style: kText(11.5, color: K.stone500))),
          ]),
          _section('Coming up', [
            if (upcoming.isEmpty) Text('No events coming up.', style: kText(12, color: K.stone500)),
            for (final e in upcoming) _eventRow(e),
            if (past.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Past events', style: kText(15, weight: w900)),
              const SizedBox(height: 8),
              for (final e in past) _eventRow(e),
            ],
          ]),
        ];
      case 'money':
        final shown = _earnings.where((e) => _earningFilter == 'all' || (_earningFilter == 'events' ? e['source_type'] != 'customer_referral' : e['source_type'] == _earningFilter)).toList();
        body = [
          _stats([
            ('Ready to withdraw', _rwf(available)),
            ('Waiting', _rwf(waiting)),
            ('From customers you sent', _rwf(_sum(referralEarnings))),
            ('From events', _rwf(_sum(eventEarnings))),
          ]),
          if (recovery > 0) _note('${_rwf(recovery)} from refunded orders will come out of your next payout.', warn: true),
          _section('Withdraw', [
            Text('Paid to the mobile money number on your host account.', style: kText(12, color: K.stone500)),
            _field('Amount (RWF)', _withdrawalAmount),
            if (available > 0) _link('Withdraw all', () => setState(() => _withdrawalAmount.text = '$available')),
            const SizedBox(height: 6),
            GradientButton(label: _busy ? 'Requesting…' : 'Withdraw', onTap: _busy || available <= 0 ? null : _requestPayout),
            const SizedBox(height: 14),
            Text('Payouts', style: kText(14, weight: w900)),
            const SizedBox(height: 8),
            if (_withdrawals.isEmpty) Text('No payouts yet.', style: kText(12, color: K.stone500)),
            for (final w in _withdrawals)
              _rowBox(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text('Payout ${_rwf(w['amount_rwf'])}', style: kText(12.5))),
                  Text(
                    _withdrawalStatus['${w['status']}'] ?? _label(w['status']),
                    style: kText(12.5, weight: w900, color: w['status'] == 'completed' ? const Color(0xFF15803D) : w['status'] == 'failed' ? K.red500 : const Color(0xFFB45309)),
                  ),
                ]),
                Text(
                  [
                    _date(w['created_at'], time: true),
                    if ('${w['reference'] ?? ''}'.isNotEmpty) '${w['reference']}',
                    if (_n(w['recovery_rwf']) > 0) '${_rwf(w['recovery_rwf'])} kept back for refunds',
                  ].join(' · '),
                  style: kText(11.5, color: K.stone500),
                ),
                if (w['status'] == 'failed' && '${w['failure_reason'] ?? ''}'.isNotEmpty) Text('${w['failure_reason']}', style: kText(11.5, color: K.red500)),
              ])),
          ]),
          _section('Earnings and payouts', [
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final f in const [('all', 'All'), ('customer_referral', 'Customers'), ('events', 'Events')])
                ChoiceChip(
                  label: Text(f.$2),
                  selected: _earningFilter == f.$1,
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    _earningFilter = f.$1;
                    _earningsShown = 15;
                  }),
                ),
            ]),
            const SizedBox(height: 8),
            if (shown.isEmpty) Text('No earnings yet.', style: kText(12, color: K.stone500)),
            for (final e in shown.take(_earningsShown)) _earningRow(e, detail: true),
            if (shown.length > _earningsShown) _link('Show more', () => setState(() => _earningsShown += 15)),
          ]),
        ];
      default:
        body = [
          _stats([
            ('Ready to withdraw', _rwf(available)),
            ('Waiting', _rwf(waiting)),
            ('Paid to you', _rwf(_summary['paid_rwf'])),
            ('Active partners', '${active.length}'),
            ('Earned this month', _rwf(earnedThisMonth)),
            ('Customers you sent', '$customersSent'),
            ('Working codes', '${liveCodes.length}'),
            ('Upcoming events', '${upcoming.length}'),
          ]),
          if (_n(_summary['awaiting_business_rwf']) > 0)
            _note('${_rwf(_summary['awaiting_business_rwf'])} is waiting for the restaurant: it pays you from its KitchenLink earnings, and you can withdraw it once it has.'),
          if (recovery > 0) _note('${_rwf(recovery)} from refunded orders will come out of your next payout.', warn: true),
          invitationsBox,
          if (steps.any((st) => !st.done))
            _section('Get started', [
              for (final st in steps)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => open(st.tab),
                  child: _rowBox(Row(children: [
                    Icon(st.done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 22, color: st.done ? const Color(0xFF15803D) : K.stone400),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        st.label,
                        style: kText(13, weight: st.done ? FontWeight.w500 : FontWeight.w800, color: st.done ? K.stone400 : K.gray900).copyWith(decoration: st.done ? TextDecoration.lineThrough : null),
                      ),
                    ),
                  ])),
                ),
            ]),
          _section('My codes', [
            if (liveCodes.isEmpty) Text('No working codes. Press “Get a code” next to a restaurant.', style: kText(12, color: K.stone500)),
            for (final code in liveCodes.take(2)) _codeCard(code),
            _link('See all', () => open('codes')),
          ]),
          _section('Next event', [
            if (nextEvent != null) _eventRow(nextEvent) else Text('No events coming up.', style: kText(12, color: K.stone500)),
            _link('Plan an event', () => open('events')),
          ]),
          _section('Best restaurants', [
            if (best.isEmpty) Text('Your restaurants show here once you earn from them.', style: kText(12, color: K.stone500)),
            for (final r in best.take(3))
              _rowBox(Row(children: [
                Expanded(child: Text('${_vendorName(r.partner)} · ${r.stats.customers} customers', style: kText(12.5), overflow: TextOverflow.ellipsis)),
                Text(_rwf(r.stats.earned), style: kText(12.5, weight: w900)),
              ])),
          ]),
          _section('Latest earnings', [
            if (_earnings.isEmpty) Text('No earnings yet.', style: kText(12, color: K.stone500)),
            for (final e in _earnings.take(4)) _earningRow(e),
            _link('See all', () => open('money')),
          ]),
        ];
    }
    return [header, tabs, const SizedBox(height: 12), ...body];
  }
}
