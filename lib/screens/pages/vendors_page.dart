import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_client.dart';
import '../../config.dart';
import '../../state/admin_session.dart';
import '../../ui/format.dart';
import '../../ui/maps.dart';
import '../../ui/open_document.dart' as document;
import '../../ui/query.dart';
import '../../ui/status_sheet.dart';
import '../../ui/theme.dart';
import '../../ui/vendor_types.dart';
import '../../ui/widgets.dart';

const vendorStatuses = ['pending', 'approved', 'rejected', 'suspended'];

Future<void> openMaps(dynamic lat, dynamic lng) =>
    launchUrl(Uri.parse('https://www.google.com/maps?q=$lat,$lng'), mode: LaunchMode.externalApplication);

/// Approve, suspend and inspect marketplace kitchens.
class VendorsPage extends StatefulWidget {
  const VendorsPage({super.key, this.focusId});

  final String? focusId;

  @override
  State<VendorsPage> createState() => _VendorsPageState();
}

class _VendorsPageState extends State<VendorsPage> {
  late final session = context.read<AdminSession>();
  String status = '';
  String service = '';
  String search = '';
  List<String> types = [];
  bool groupByType = false;
  int page = 1;

  late final listQuery = Query<Json>(
    () async => jmap(await session.api.listVendors({
      'status': status,
      'service': service,
      'search': search,
      'vendor_type': types.isEmpty ? null : types.join(','),
      'page': page,
      'limit': 20,
    })),
    client: session.client,
  );
  late final countsQuery = Query<Json>(() async => jmap(await session.api.vendorCounts()), client: session.client);
  // Kitchens whose nationwide consent needs review (the website's ConsentReviewList).
  late final reviewQuery = Query<Json>(() async => jmap(await session.api.consentRequests({'status': 'pending', 'limit': 1})), client: session.client);

  @override
  void initState() {
    super.initState();
    if (widget.focusId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openVendor(widget.focusId!));
    }
  }

  @override
  void dispose() {
    listQuery.dispose();
    countsQuery.dispose();
    reviewQuery.dispose();
    super.dispose();
  }

  void apply(VoidCallback change) {
    setState(() {
      change();
      page = 1;
    });
    listQuery.load();
  }

  void _openVendor(String id) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => VendorDetailScreen(vendorId: id)));

  Future<void> _changeStatus(Json vendor) async {
    final docs = jlist(vendor['verification_documents']);
    final result = await showAppSheet<dynamic>(
      context,
      StatusSheet(
        title: 'Change status · ${jstr(vendor['name'])}',
        statuses: vendorStatuses,
        current: jstr(vendor['status']),
        approveBlocked: vendor['status'] != 'approved' && docs.isNotEmpty && vendor['documents_reviewed_at'] == null,
        onSubmit: (payload) => session.api.setVendorStatus(jstr(vendor['id']), payload),
      ),
    );
    if (result != null && mounted) showToast(context, _statusToast(result));
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final searchBox = WebSearchInput(hint: 'Search vendors by name…', onSubmit: (value) => apply(() => search = value));
    final statusSelect = WebSelect<String>(
      value: status,
      options: const {'': 'All statuses', 'pending': 'Pending', 'approved': 'Approved', 'rejected': 'Rejected', 'suspended': 'Suspended'},
      onChanged: (value) => apply(() => status = value),
    );
    // Food (kitchens) or groceries (shops); both by default.
    final serviceSelect = WebSelect<String>(
      value: service,
      options: const {'': 'Food and groceries', 'food': 'Food (kitchens)', 'grocery': 'Groceries (shops)'},
      onChanged: (value) => apply(() => service = value),
    );
    final viewport = MediaQuery.sizeOf(context).width;

    return PageBody(
      onRefresh: () async {
        await Future.wait([listQuery.load(), countsQuery.load(silent: true), reviewQuery.load(silent: true)]);
      },
      children: [
        const PageHeader(title: 'Vendors', description: 'Approve, suspend and inspect marketplace kitchens.'),
        ListenableBuilder(
          listenable: countsQuery,
          builder: (context, _) {
            final counts = countsQuery.data;
            if (counts == null) return const SizedBox.shrink();
            // `grid-cols-2 lg:grid-cols-5 gap-3`.
            return ResponsiveGrid(minWidth: 1, maxColumns: viewport >= 1024 ? 5 : 2, children: [
              StatCard(label: 'Total', value: formatNumber(counts['total'])),
              StatCard(label: 'Pending', value: formatNumber(counts['pending'])),
              StatCard(label: 'Approved', value: formatNumber(counts['approved'])),
              StatCard(label: 'Rejected', value: formatNumber(counts['rejected'])),
              StatCard(label: 'Suspended', value: formatNumber(counts['suspended'])),
            ]);
          },
        ),
        ListenableBuilder(
          listenable: reviewQuery,
          builder: (context, _) {
            final kitchens = jlist(reviewQuery.data?['needs_review']);
            if (kitchens.isEmpty) return const SizedBox.shrink();
            final n = kitchens.length;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(color: Tone.amber.background(context), borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  '$n ${n == 1 ? 'kitchen takes' : 'kitchens take'} nationwide orders without having agreed to it (switched on before consent was asked). They stay on until the kitchen confirms or stops. Open one to ask it to confirm.',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Tone.amber.foreground(context)),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final k in kitchens.take(30))
                    ActionChip(label: Text(jstr(k['name'])), onPressed: () => _openVendor(jstr(k['vendor_id']))),
                  if (n > 30) Text('and ${n - 30} more', style: const TextStyle(fontSize: 11)),
                ]),
              ]),
            );
          },
        ),
        SectionCard(
          title: 'Filters',
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // `grid-cols-1 sm:grid-cols-2 lg:grid-cols-3`, search spanning two columns.
            if (viewport >= 1024)
              Row(children: [
                Expanded(flex: 2, child: searchBox),
                const SizedBox(width: 12),
                Expanded(child: statusSelect),
                const SizedBox(width: 12),
                Expanded(child: serviceSelect),
              ])
            else if (viewport >= 640)
              Column(children: spaced([searchBox, Row(children: [Expanded(child: statusSelect), const SizedBox(width: 12), Expanded(child: serviceSelect)])]))
            else
              Column(children: spaced([searchBox, statusSelect, serviceSelect])),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: listQuery,
              builder: (context, _) => VendorTypeFilter(
                value: types,
                counts: _typeCounts(listQuery.data),
                onChanged: (codes) => apply(() => types = codes),
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () => setState(() => groupByType = !groupByType),
              child: Row(children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: Checkbox(
                    value: groupByType,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (value) => setState(() => groupByType = value ?? false),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text('Group the list by vendor type', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textSecondary)),
                ),
              ]),
            ),
          ]),
        ),
        SectionCard(
          child: QueryView<Json>(
            query: listQuery,
            builder: (context, data) {
              var items = jlist(data['items']);
              if (items.isEmpty) {
                return const EmptyState(icon: Icons.storefront_outlined, title: 'No vendors found', description: 'Adjust the filters above.');
              }
              final typeCounts = _typeCounts(data);
              if (groupByType) {
                int order(Json v) => vendorTypes.indexWhere((t) => t.code == vendorTypeOf(v['vendor_type']).code);
                items = [...items]..sort((a, b) => order(a).compareTo(order(b)));
              }
              // A header row before each type when grouped.
              final groups = <int, Widget>{};
              if (groupByType) {
                for (var i = 0; i < items.length; i++) {
                  final code = vendorTypeOf(items[i]['vendor_type']).code;
                  if (i > 0 && vendorTypeOf(items[i - 1]['vendor_type']).code == code) continue;
                  final onPage = items.where((row) => vendorTypeOf(row['vendor_type']).code == code).length;
                  groups[i] = Row(mainAxisSize: MainAxisSize.min, children: [
                    VendorTypeBadge(code),
                    const SizedBox(width: 8),
                    Text(
                      softWrap: false,
                      '$onPage on this page${typeCounts[code] != null ? ' · ${typeCounts[code]} in total' : ''}',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.muted),
                    ),
                  ]);
                }
              }
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                WebTable(
                  columns: const [
                    WebColumn('Vendor'),
                    WebColumn('Contact'),
                    WebColumn('Status', nowrap: true),
                    WebColumn('Sales'),
                    WebColumn('Joined'),
                    WebColumn('', alignEnd: true, nowrap: true),
                  ],
                  groupRows: groups,
                  rows: [for (final vendor in items) _vendorRow(vendor)],
                ),
                Pager.of(data, onPage: (next) {
                  setState(() => page = next);
                  listQuery.load();
                }),
              ]);
            },
          ),
        ),
      ],
    );
  }

  Map<String, int> _typeCounts(Json? data) => {
        for (final row in jlist(data?['type_counts'])) jstr(row['code']): jint(row['count']),
      };

  List<Widget> _vendorRow(Json vendor) {
    final p = Palette.of(context);
    final request = vendor['vendor_type_request'] is Map ? jmap(vendor['vendor_type_request']) : null;
    return [
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(jstr(vendor['name']), style: TextStyle(fontSize: 14, height: 1.43, fontWeight: FontWeight.w700, color: p.text)),
        const SizedBox(height: 4),
        Wrap(spacing: 4, runSpacing: 4, children: [
          VendorTypeBadge(vendor['vendor_type'], small: true),
          if (jmap(vendor['nationwide'])['enabled'] == true) const ToneBadge('Nationwide', tone: Tone.violet),
          if (jmap(jmap(vendor['nationwide'])['consent'])['needs_review'] == true) const ToneBadge('Consent to review', tone: Tone.amber),
          if (request != null) ToneBadge('Wants ${jstr(request['vendor_type_label'])}', tone: Tone.amber),
        ]),
      ]),
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(jstr(vendor['phone'], '—'), style: TextStyle(fontSize: 14, color: p.textSecondary)),
        Text(jstr(vendor['neighborhood']), style: TextStyle(fontSize: 11, color: p.faint)),
      ]),
      Row(mainAxisSize: MainAxisSize.min, children: [
        StatusBadge(jstr(vendor['status'])),
        const SizedBox(width: 4),
        ToneBadge(vendor['is_open'] == true ? 'Store open' : 'Store closed', tone: vendor['is_open'] == true ? Tone.green : Tone.slate),
      ]),
      Text(formatRwf(vendor['total_sales_rwf']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.textSecondary)),
      Text(formatDate(vendor['created_at'], withTime: false), style: TextStyle(fontSize: 12, color: p.muted)),
      Row(mainAxisSize: MainAxisSize.min, children: [
        SmallButton('View', ghost: true, onPressed: () => _openVendor(jstr(vendor['id']))),
        if (session.can('vendors:write')) ...[const SizedBox(width: 6), SmallButton('Status', onPressed: () => _changeStatus(vendor))],
      ]),
    ];
  }
}

String _statusToast(dynamic result) {
  final cancelled = jint(jmap(result)['cancelled_orders']);
  return cancelled > 0 ? 'Vendor updated. $cancelled open order(s) cancelled.' : 'Vendor status updated.';
}

/// One kitchen: money, type and nationwide settings, location, verification
/// documents (each must be opened before they can be marked reviewed), and
/// recent orders.
class VendorDetailScreen extends StatefulWidget {
  const VendorDetailScreen({super.key, required this.vendorId});

  final String vendorId;

  @override
  State<VendorDetailScreen> createState() => _VendorDetailScreenState();
}

class _VendorDetailScreenState extends State<VendorDetailScreen> {
  late final session = context.read<AdminSession>();
  late final query = Query<Json>(() async => jmap(await session.api.getVendor(widget.vendorId)), client: session.client);
  // The kitchen's consent requests (newest first): vendor type proposals and nationwide invitations.
  late final consent = Query<Json>(() async => jmap(await session.api.vendorConsentRequests(widget.vendorId)), client: session.client);
  final typeReason = TextEditingController();
  final nationwideReason = TextEditingController();
  final viewedDocs = <int>{};
  String docError = '';
  String? newType;
  bool busy = false;
  Object? actionError;

  @override
  void dispose() {
    query.dispose();
    consent.dispose();
    typeReason.dispose();
    nationwideReason.dispose();
    super.dispose();
  }

  /// Propose a type or invite to nationwide events: nothing changes unless the kitchen accepts.
  Future<void> propose(Json body, String message, VoidCallback clear) => act(() async {
        final result = await session.api.proposeVendorChange(widget.vendorId, body);
        clear();
        await Future.wait([query.load(), consent.load()]);
        return result;
      }, (_) => message);

  Future<void> withdraw(String requestId) => act(() async {
        final result = await session.api.withdrawConsentRequest(requestId);
        await Future.wait([query.load(), consent.load()]);
        return result;
      }, (_) => 'Request withdrawn. Nothing changed.');

  List<Json> get _requests => jlist(consent.data?['requests']);

  Future<void> act(Future<dynamic> Function() action, String Function(dynamic result) message) async {
    setState(() {
      busy = true;
      actionError = null;
    });
    try {
      final result = await action();
      if (mounted) showToast(context, message(result));
    } catch (err) {
      if (mounted) setState(() => actionError = err);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // Private documents open with the admin's sign-in (they have no public link).
  Future<void> openDocument(Json doc, int index) async {
    setState(() => docError = '');
    try {
      final url = jstr(doc['url']);
      if (url.isNotEmpty) {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      } else {
        final (bytes, type) = await session.client.file(jstr(doc['download_path']));
        if (type.startsWith('image/')) {
          if (!mounted) return;
          await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text(jstr(doc['label'], 'Document ${index + 1}'))),
              body: InteractiveViewer(maxScale: 6, child: Center(child: Image.memory(bytes))),
            ),
          ));
        } else {
          await document.openDocument(bytes, type.split(';').first, 'vendor-document-${widget.vendorId}-$index');
        }
      }
      setState(() => viewedDocs.add(index));
    } catch (err) {
      final message = ErrorNote.messageOf(err);
      setState(() => docError = message.isEmpty || message == 'Something went wrong.' ? 'Could not open the document.' : message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: query,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text(jstr(jmap(query.data?['vendor'])['name'], 'Vendor details'))),
        body: QueryView<Json>(query: query, builder: (context, data) => _body(data)),
      ),
    );
  }

  Widget _body(Json data) {
    final vendor = jmap(data['vendor']);
    final canWrite = session.can('vendors:write');
    final documents = jlist(vendor['verification_documents']);
    final reviewed = vendor['documents_reviewed_at'] != null;
    final allViewed = documents.isNotEmpty && List.generate(documents.length, (i) => i).every(viewedDocs.contains);
    final reason = jstr(vendor['suspension_reason'], jstr(vendor['rejection_reason']));
    final recent = jlist(data['recent_orders']);

    return PageBody(onRefresh: query.load, children: [
      ResponsiveGrid(minWidth: 140, children: [
        InfoTile('Status', '', child: StatusBadge(jstr(vendor['status']))),
        InfoTile('Type', '', child: VendorTypeBadge(vendor['vendor_type'])),
        InfoTile('Rating', jstr(vendor['rating'], '—')),
        InfoTile('Total Sales', formatRwf(vendor['total_sales_rwf'])),
        InfoTile('Balance', formatRwf(vendor['available_balance_rwf'])),
        InfoTile('Phone', jstr(vendor['phone'], '—')),
      ]),
      ListenableBuilder(
        listenable: consent,
        builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
          _typeCard(vendor, canWrite),
          _nationwideCard(vendor, canWrite),
          if (_requests.isNotEmpty) _consentHistory(),
        ], 16)),
      ),
      _locationCard(vendor),
      if (reason.isNotEmpty) Note(reason),
      SectionCard(
        title: 'Verification documents',
        action: reviewed
            ? const ToneBadge('Reviewed', tone: Tone.green, icon: Icons.verified_user_outlined)
            : const ToneBadge('Not reviewed', tone: Tone.amber, icon: Icons.gpp_maybe_outlined),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
          if (documents.isEmpty) const Hint('No verification documents uploaded.'),
          for (var i = 0; i < documents.length; i++)
            Row(children: [
              const Icon(Icons.description_outlined),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(jstr(documents[i]['label'], 'Document ${i + 1}'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Hint(formatDate(documents[i]['uploaded_at'], withTime: false)),
                ]),
              ),
              viewedDocs.contains(i)
                  ? TextButton.icon(onPressed: () => openDocument(documents[i], i), icon: const Icon(Icons.check, size: 16), label: const Text('Opened'))
                  : OutlinedButton.icon(onPressed: () => openDocument(documents[i], i), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('Open')),
            ]),
          if (docError.isNotEmpty) Note(docError),
          if (canWrite && !reviewed && documents.isNotEmpty)
            Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              BusyButton(
                label: 'Mark documents as reviewed',
                icon: Icons.check_circle_outline,
                busy: busy,
                onPressed: allViewed ? () => act(() => session.api.reviewVendorDocuments(widget.vendorId), (_) => 'Verification documents marked as reviewed.') : null,
              ),
              if (!allViewed) Hint('Open every document above first (${viewedDocs.length}/${documents.length}).'),
            ]),
          if (canWrite && vendor['status'] != 'approved')
            Note(
              reviewed ? 'Documents reviewed. You can approve this vendor.' : 'Review and confirm the documents before approving.',
              tone: Tone.green,
              action: FilledButton(
                onPressed: !reviewed || busy
                    ? null
                    : () => act(() => session.api.setVendorStatus(widget.vendorId, {'status': 'approved'}), _statusToast),
                child: const Text('Approve vendor'),
              ),
            ),
          if (actionError != null) ErrorNote(error: actionError),
        ], 10)),
      ),
      SectionCard(
        title: 'Recent orders',
        padding: EdgeInsets.zero,
        child: recent.isEmpty
            ? const Padding(padding: EdgeInsets.all(16), child: Hint('No recent orders.'))
            : Column(children: [
                for (var i = 0; i < recent.length; i++) ...[
                  if (i > 0) const Divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(children: [
                      Expanded(child: Text(jstr(recent[i]['order_number']), style: const TextStyle(fontWeight: FontWeight.w700))),
                      Text(formatRwf(recent[i]['total_amount_rwf'])),
                      const SizedBox(width: 8),
                      StatusBadge(jstr(recent[i]['status_label'], jstr(recent[i]['status']))),
                    ]),
                  ),
                ],
              ]),
      ),
    ]);
  }

  /// A proposal still waiting for the kitchen (not active).
  Widget _pending(Json request, bool canWrite) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Tone.amber.background(context), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: spaced([
          Text('${trn('Proposed (not active)')}: ${jstr(request['current_label'])} → ${jstr(request['proposed_label'])}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          Hint(
            '${trn('Sent by')} ${jstr(jmap(request['requested_by'])['name'], tr('an administrator'))} ${trn('on')} ${formatDate(request['created_at'])}'
            '${request['expires_at'] != null ? ' · ${trn('expires')} ${formatDate(request['expires_at'])}' : ''}'
            '${jstr(request['reason']).isNotEmpty ? ' · “${jstr(request['reason'])}”' : ''}',
          ),
          if (canWrite) OutlinedButton(onPressed: busy ? null : () => withdraw(jstr(request['id'])), child: const Text('Withdraw request')),
        ], 6)),
      );

  /// Vendor type: the kitchen's own request (approve / decline), or the
  /// admin's proposal, which the kitchen accepts or rejects. Never set
  /// directly (the website's VendorTypeAdmin).
  Widget _typeCard(Json vendor, bool canWrite) {
    final request = vendor['vendor_type_request'] is Map ? jmap(vendor['vendor_type_request']) : null;
    final currentCode = vendorTypeOf(vendor['vendor_type']).code;
    final pending = _requests.where((r) => r['kind'] == 'vendor_type' && r['status'] == 'pending').firstOrNull;
    final accepted = _requests.where((r) => r['kind'] == 'vendor_type' && r['status'] == 'accepted').firstOrNull;
    return SectionCard(
      title: 'Vendor type',
      action: VendorTypeBadge(vendor['vendor_type']),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
        if (accepted != null)
          Hint(
            '${trn('Approved by the kitchen')}: ${jstr(accepted['current_label'])} → ${jstr(accepted['proposed_label'])}, ${trn('by')} ${jstr(jmap(accepted['responded_by'])['name'], tr('the kitchen'))} ${trn('on')} ${formatDate(accepted['responded_at'])}.',
          ),
        if (request != null)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Tone.amber.background(context), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: spaced([
              Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                const Text('The kitchen asked to change from', style: TextStyle(fontSize: 12.5)),
                VendorTypeBadge(vendor['vendor_type']),
                const Text('to', style: TextStyle(fontSize: 12.5)),
                VendorTypeBadge(request['vendor_type']),
                if (request['requested_at'] != null) Hint('· ${formatDate(request['requested_at'])}'),
              ]),
              if (jstr(request['reason']).isNotEmpty) Text('“${jstr(request['reason'])}”', style: const TextStyle(fontSize: 12.5)),
              if (canWrite)
                Wrap(spacing: 8, children: [
                  FilledButton(
                    onPressed: busy ? null : () => act(() => session.api.setVendorType(widget.vendorId, {'decision': 'approve'}), (_) => 'Type change approved.'),
                    child: const Text('Approve change'),
                  ),
                  OutlinedButton(
                    onPressed: busy ? null : () => act(() => session.api.setVendorType(widget.vendorId, {'decision': 'reject'}), (_) => 'Type change request declined.'),
                    child: const Text('Decline'),
                  ),
                ]),
            ], 8)),
          ),
        if (pending != null) _pending(pending, canWrite),
        if (request == null && pending == null && canWrite) ...[
          const Hint('The kitchen chose its type. You can propose another one: it changes only if the kitchen accepts.'),
          Dropdown<String>(
            value: newType ?? '',
            options: {
              '': 'Propose type…',
              for (final type in vendorTypes.where((t) => t.code != currentCode)) type.code: type.label,
            },
            onChanged: (value) => setState(() => newType = value.isEmpty ? null : value),
          ),
          TextField(controller: typeReason, maxLength: 300, decoration: InputDecoration(hintText: trn('Why? (shown to the kitchen)'))),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: newType == null || busy
                  ? null
                  : () => propose(
                        {'kind': 'vendor_type', 'proposed_value': newType, 'reason': typeReason.text.trim()},
                        'Proposal sent. The type changes only if the kitchen accepts.',
                        () => setState(() {
                          newType = null;
                          typeReason.clear();
                        }),
                      ),
              child: Text(busy ? 'Sending…' : 'Send proposal'),
            ),
          ),
        ],
      ], 10)),
    );
  }

  static const _consentText = {
    'opted_in': 'The kitchen agreed',
    'opted_out': 'The kitchen stopped taking part',
    'not_given': 'Not taking part',
    'legacy_unconfirmed': 'On without the kitchen’s consent (from before consent was asked): needs review',
  };

  /// Nationwide events: the kitchen's own choice. The admin invites; the
  /// kitchen accepts, declines or stops (the website's NationwideAdmin).
  Widget _nationwideCard(Json vendor, bool canWrite) {
    final nationwide = jmap(vendor['nationwide']);
    final consentInfo = jmap(nationwide['consent']);
    final status = jstr(consentInfo['status']).isNotEmpty ? jstr(consentInfo['status']) : (nationwide['enabled'] == true ? 'legacy_unconfirmed' : 'not_given');
    final pending = _requests.where((r) => r['kind'] == 'nationwide' && r['status'] == 'pending').firstOrNull;
    final confirm = status == 'legacy_unconfirmed';
    final by = jstr(jmap(consentInfo['by'])['name']);
    return SectionCard(
      title: 'Nationwide events',
      action: ToneBadge(nationwide['enabled'] == true ? 'On' : 'Off', tone: nationwide['enabled'] == true ? Tone.violet : Tone.slate),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
        Text(
          '${trn(_consentText[status] ?? _consentText['not_given']!)}${by.isNotEmpty && (status == 'opted_in' || status == 'opted_out') ? ' ($by, ${formatDate(consentInfo['at'])})' : ''}.',
          style: TextStyle(fontSize: 12.5, fontWeight: confirm ? FontWeight.w700 : FontWeight.w400, color: confirm ? Tone.amber.foreground(context) : null),
        ),
        Hint("Takes orders anywhere in Rwanda. Orders beyond the delivery workers' range are brought by the kitchen itself, for its travel fee "
            '(${formatNumber(nationwide['travel_base_fee_rwf'])} RWF + ${formatNumber(nationwide['travel_per_km_rwf'])} RWF/km). Optional for every kitchen${nationwide['by_type'] == true ? '; Caterers are good candidates' : ''}.'),
        if (pending != null) _pending(pending, canWrite),
        if (pending == null && status != 'opted_in' && canWrite) ...[
          TextField(controller: nationwideReason, maxLength: 300, decoration: InputDecoration(hintText: trn('Why? (shown to the kitchen)'))),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: busy
                  ? null
                  : () => propose(
                        {'kind': 'nationwide', 'proposed_value': true, 'reason': nationwideReason.text.trim()},
                        'Invitation sent. Nothing changes unless the kitchen accepts.',
                        nationwideReason.clear,
                      ),
              child: Text(busy ? 'Sending…' : confirm ? 'Ask the kitchen to confirm' : 'Invite to nationwide events'),
            ),
          ),
        ],
      ], 10)),
    );
  }

  static const _requestTone = {'pending': Tone.amber, 'accepted': Tone.green, 'rejected': Tone.red, 'withdrawn': Tone.slate, 'expired': Tone.slate};
  static const _requestLabel = {'pending': 'Waiting for the kitchen', 'accepted': 'Accepted', 'rejected': 'Rejected', 'withdrawn': 'Withdrawn', 'expired': 'Expired'};

  /// Every request for this kitchen: who asked, what, who answered and when.
  Widget _consentHistory() {
    String closed(Json r) => switch (jstr(r['closed_reason'])) {
          'outdated' => tr('no longer applied'),
          'time_limit' => tr('not answered in time'),
          'cancelled' => tr('withdrawn by KitchenLink'),
          _ => '',
        };
    return SectionCard(
      title: 'Consent requests',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final r in _requests)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${r['kind'] == 'vendor_type' ? trn('Vendor type') : trn('Nationwide events')}: ${r['origin'] == 'vendor' ? trn('the kitchen stopped taking part') : '${jstr(r['current_label'])} → ${jstr(r['proposed_label'])}'}',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  Hint(
                    '${r['origin'] == 'vendor' ? trn('By') : trn('Asked by')} ${jstr(jmap(r['requested_by'])['name'], '—')} · ${formatDate(r['created_at'])}'
                    '${r['responded_by'] != null && r['origin'] != 'vendor' ? ' · ${trn('answered by')} ${jstr(jmap(r['responded_by'])['name'])} (${jmap(r['responded_by'])['type'] == 'staff' ? trn('kitchen administrator') : trn('kitchen account')}) ${formatDate(r['responded_at'])}' : ''}'
                    '${closed(r).isNotEmpty ? ' · ${closed(r)}' : ''}',
                  ),
                  if (jstr(r['reason']).isNotEmpty || jstr(r['response_note']).isNotEmpty)
                    Hint('${jstr(r['reason']).isNotEmpty ? '“${jstr(r['reason'])}”' : ''} ${jstr(r['response_note']).isNotEmpty ? '${trn('Kitchen')}: “${jstr(r['response_note'])}”' : ''}'.trim()),
                ]),
              ),
              const SizedBox(width: 8),
              ToneBadge(_requestLabel[jstr(r['status'])] ?? jstr(r['status']), tone: _requestTone[jstr(r['status'])] ?? Tone.slate),
            ]),
          ),
      ]),
    );
  }

  /// The kitchen's registered location and whether the store is open — only
  /// open stores are on the customer map and offered to delivery workers.
  Widget _locationCard(Json vendor) {
    final location = jmap(vendor['location']);
    final lat = location['latitude'];
    final lng = location['longitude'];
    final hasCoords = lat is num && lng is num;
    // Vendors registered before kitchen coordinates were collected got the city centre.
    final isDefault = hasCoords && (lat - kKigaliLat).abs() < 1e-4 && (lng - kKigaliLng).abs() < 1e-4;
    final address = [jstr(vendor['address']), jstr(vendor['neighborhood'])].where((s) => s.isNotEmpty).join(', ');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: spaced([
            const SectionLabel('Kitchen location'),
            Text(address.isEmpty ? 'No address' : address, style: const TextStyle(fontWeight: FontWeight.w700)),
            Hint('${hasCoords ? '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}' : 'No coordinates'}'
                '${location['updated_at'] != null ? ' · set ${formatDate(location['updated_at'])}' : ''}'),
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              ToneBadge(vendor['is_open'] == true ? 'Store open · on the map' : 'Store closed · hidden', tone: vendor['is_open'] == true ? Tone.green : Tone.slate),
              if (hasCoords)
                TextButton.icon(onPressed: () => openMaps(lat, lng), icon: const Icon(Icons.open_in_new, size: 15), label: const Text('Google Maps')),
            ]),
            if (isDefault)
              const Note('This is the Kigali city-centre default, not the real kitchen. Ask the vendor to set their location in Profile.', tone: Tone.amber),
          ], 6)),
        ),
        if (hasCoords) LiveRouteMap.kitchen(lat.toDouble(), lng.toDouble()),
      ]),
    );
  }
}
