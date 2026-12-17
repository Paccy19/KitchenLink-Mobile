import 'package:flutter/material.dart' hide Text;
import 'package:provider/provider.dart';

import '../../i18n/kl_text.dart';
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
  String _latestCode = '';
  String? _error;
  bool _busy = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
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

  Future<void> _generateCode(Json partner) async {
    await _run(() async {
      final result = await context.read<CustomerApi>().generateHostReferral({
        'vendor_id': partner['vendor_id'],
        'partnership_id': partner['id'],
      });
      setState(() => _latestCode = (result['code'] ?? '').toString());
      await _load();
    });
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
                          'Restaurant ${(partner['vendor_id'] ?? '').toString().split('-').last}',
                          style: kText(13, weight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          _label(partner['status']),
                          style: kText(11, color: K.stone500),
                        ),
                        trailing: partner['status'] == 'pending_host'
                            ? TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _acceptPartner(
                                        (partner['id'] ?? '').toString(),
                                      ),
                                child: Text(
                                  'Accept',
                                  style: kText(
                                    12,
                                    weight: FontWeight.w800,
                                    color: K.brown700,
                                  ),
                                ),
                              )
                            : partner['status'] == 'active'
                            ? IconButton(
                                onPressed: _busy
                                    ? null
                                    : () => _generateCode(partner),
                                tooltip: 'Generate referral code',
                                icon: const Icon(Icons.qr_code_2_rounded),
                              )
                            : null,
                      ),
                    if (_partners.isEmpty)
                      Text(
                        'No partnerships yet.',
                        style: kText(12, color: K.stone500),
                      ),
                    if (_latestCode.isNotEmpty)
                      Notice(
                        'New referral code: $_latestCode',
                        tone: NoticeTone.success,
                      ),
                  ]),
                  _section('Propose an event', [
                    DropdownButtonFormField<String>(
                      value: selectedVendorId,
                      decoration: marketInput('Active restaurant partner'),
                      items: activeVendorIds.map((id) {
                        return DropdownMenuItem(
                          value: id,
                          child: Text('Restaurant ${id.split('-').last}'),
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
                          '${_label(event['status'])} · ${event['scheduled_for'] ?? ''}',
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
                    if (_referrals.isNotEmpty)
                      Text(
                        'Referral codes: ${_referrals.map((item) => item['code_prefix']).join(', ')}',
                        style: kText(11, color: K.stone500),
                      ),
                  ]),
                ],
              ],
            ),
    );
  }

  String? _selectedVendorId;
}
