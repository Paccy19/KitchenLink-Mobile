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
      final result = await context.read<CustomerApi>().searchHostPartners(
        _search.text.trim(),
      );
      setState(() => _vendors = _items(result, 'vendors'));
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
                ] else ...[
                  _section('Partnerships', [
                    TextField(
                      controller: _search,
                      decoration: marketInput('Search restaurants').copyWith(
                        suffixIcon: IconButton(
                          onPressed: _busy ? null : _searchVendors,
                          icon: const Icon(Icons.search),
                        ),
                      ),
                    ),
                    _field(
                      'Referral percentage offered',
                      _referralPercent,
                      hint: '10%',
                    ),
                    for (final vendor in _vendors)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          (vendor['name'] ?? 'Restaurant').toString(),
                          style: kText(13, weight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          (vendor['neighborhood'] ?? '').toString(),
                          style: kText(11, color: K.stone500),
                        ),
                        trailing: TextButton(
                          onPressed: _busy
                              ? null
                              : () => _requestPartner(vendor),
                          child: Text(
                            'Request',
                            style: kText(
                              12,
                              weight: FontWeight.w800,
                              color: K.brown700,
                            ),
                          ),
                        ),
                      ),
                    for (final partner in _partners)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          _vendorName(partner),
                          style: kText(13, weight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          '${partner['status'] == 'pending_host' ? tr('wants you as a host') : _label(partner['status'])} · ${_terms(partner['terms'])}',
                          style: kText(11, color: K.stone500),
                        ),
                        trailing: partner['status'] == 'pending_host'
                            ? Wrap(spacing: 4, children: [
                                TextButton(
                                  onPressed: _busy ? null : () => _acceptPartner((partner['id'] ?? '').toString()),
                                  child: Text('Accept', style: kText(12, weight: FontWeight.w800, color: K.brown700)),
                                ),
                                TextButton(
                                  onPressed: _busy ? null : () => _declinePartner(partner),
                                  child: Text('Decline', style: kText(12, weight: FontWeight.w800, color: K.stone500)),
                                ),
                              ])
                            : partner['status'] == 'active'
                            ? TextButton(
                                onPressed: _busy ? null : () => _generateCode(partner),
                                child: Text('Get a code', style: kText(12, weight: FontWeight.w800, color: K.brown700)),
                              )
                            : null,
                      ),
                    if (_partners.isEmpty)
                      Text(
                        'No partnerships yet.',
                        style: kText(12, color: K.stone500),
                      ),
                  ]),
                  _section('My codes', [
                    Text(
                      'Get a code for a restaurant and share it. A code works for 24 hours and for many customers.',
                      style: kText(12, color: K.stone500),
                    ),
                    const SizedBox(height: 8),
                    for (final code in _referrals.where((c) => c['status'] == 'active' && _timeLeft(c['expires_at']) != null))
                      _codeCard(code),
                    if (!_referrals.any((c) => c['status'] == 'active' && _timeLeft(c['expires_at']) != null))
                      Text(
                        'No working codes. Press “Get a code” next to a restaurant.',
                        style: kText(12, color: K.stone500),
                      ),
                    if (_referrals.any((c) => !(c['status'] == 'active' && _timeLeft(c['expires_at']) != null)))
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text('Old codes', style: kText(12.5, color: K.stone500)),
                        children: [
                          for (final code in _referrals.where((c) => !(c['status'] == 'active' && _timeLeft(c['expires_at']) != null)))
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '${(code['code'] ?? '').toString().isNotEmpty ? code['code'] : '${code['code_prefix'] ?? ''}••••'} · ${_vendorName(code)} · used ${code['redemption_count'] ?? 0} times',
                                style: kText(11.5, color: K.stone500),
                              ),
                            ),
                        ],
                      ),
                  ]),
                  _section('Propose an event', [
                    DropdownButtonFormField<String>(
                      value: selectedVendorId,
                      decoration: marketInput('Active restaurant partner'),
                      items: activeVendorIds.map((id) {
                        final partner = _partners.firstWhere(
                          (p) => (p['vendor_id'] ?? '').toString() == id,
                          orElse: () => const {},
                        );
                        return DropdownMenuItem(
                          value: id,
                          child: Text(_vendorName(partner)),
                        );
                      }).toList(),
                      onChanged: (value) =>
                          setState(() => _selectedVendorId = value),
                    ),
                    _field('Event title', _eventTitle),
                    _field('Description', _eventDescription, lines: 2),
                    _field('Expected attendance', _attendance),
                    OutlinedButton.icon(
                      onPressed: _chooseEventDate,
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        _eventDate == null
                            ? 'Choose event date and time'
                            : _eventDate!.toLocal().toString(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    GradientButton(
                      label: _busy ? 'Submitting…' : 'Propose event',
                      onTap: _busy || selectedVendorId == null
                          ? null
                          : () => _proposeEvent(selectedVendorId),
                    ),
                  ]),
                  _section('Events', [
                    for (final event in _events)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          (event['title'] ?? 'Host event').toString(),
                          style: kText(13, weight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          '${_vendorName(event)} · ${_label(event['status'])} · ${DateTime.tryParse((event['scheduled_for'] ?? '').toString())?.toLocal().toString().substring(0, 16) ?? ''}',
                          style: kText(11, color: K.stone500),
                        ),
                      ),
                    if (_events.isEmpty)
                      Text(
                        'No event proposals yet.',
                        style: kText(12, color: K.stone500),
                      ),
                  ]),
                  _section('Earnings & payouts', [
                    Text(
                      'Available: ${_summary['available_rwf'] ?? 0} RWF · Pending: ${_summary['pending_rwf'] ?? 0} RWF · Paid: ${_summary['paid_rwf'] ?? 0} RWF',
                      style: kText(12, weight: FontWeight.w800),
                    ),
                    // Earned, but the restaurant's balance has not covered it yet.
                    if ((_summary['awaiting_business_rwf'] as num? ?? 0) > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '${_summary['awaiting_business_rwf']} RWF is waiting for the restaurant: you can withdraw it once their sales cover it.',
                          style: kText(
                            11,
                            color: K.tone(const Color(0xFFB45309)),
                          ),
                        ),
                      ),
                    if ((_summary['recovery_due_rwf'] as num? ?? 0) > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Refund recovery due: ${_summary['recovery_due_rwf']} RWF',
                          style: kText(
                            11,
                            color: K.tone(const Color(0xFFB45309)),
                          ),
                        ),
                      ),
                    _field('Withdrawal amount (RWF)', _withdrawalAmount),
                    const SizedBox(height: 8),
                    GradientButton(
                      label: _busy ? 'Requesting…' : 'Request payout',
                      onTap: _busy ? null : _requestPayout,
                    ),
                    for (final earning in _earnings.take(8))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${earning['amount_rwf'] ?? 0} RWF',
                          style: kText(12, weight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          '${_label(earning['source_type'])} · ${earning['waiting_for_business'] == true ? 'Waiting for the restaurant' : _label(earning['status'])}',
                          style: kText(11, color: K.stone500),
                        ),
                      ),
                    for (final withdrawal in _withdrawals.take(5))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${withdrawal['amount_rwf'] ?? 0} RWF payout',
                          style: kText(12, weight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          '${_label(withdrawal['status'])}${(withdrawal['recovery_rwf'] as num? ?? 0) > 0 ? ' · RWF ${withdrawal['recovery_rwf']} kept back for refunds' : ''}',
                          style: kText(11, color: K.stone500),
                        ),
                      ),

                  ]),
                ],
              ],
            ),
    );
  }

  String? _selectedVendorId;
}
