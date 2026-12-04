import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/network/json.dart';
import '../../core/polled_notifier.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/async_body.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/feedback.dart';
import '../workspace/workspace.dart';

/// One delivery order on the kitchen's board (`GET /vendor/deliveries`).
class KitchenDelivery {
  KitchenDelivery(this.raw);
  final Json raw;

  String get id => str(raw['id']);
  String get orderNumber => str(raw['order_number']);
  String get status => str(raw['status']);
  bool get byKitchen => raw['by'] == 'kitchen';
  String get courierStatus => str(raw['courier_status'], 'unassigned');
  Json? get courier => raw['courier'] is Map ? asJson(raw['courier']) : null;
  DateTime? get offerUntil => dateOrNull(raw['offer_until']);
  bool get canTake => boolOf(raw['can_take']);
  bool get canAssign => boolOf(raw['can_assign']);
  bool get canRelease => boolOf(raw['can_release']);
  String? get packing => strOrNull(raw['packing']);
  bool get ready => boolOf(raw['ready']);
  String get address => str(raw['address']);
  String get landmark => str(raw['landmark']);
  String get lastNote => str(raw['last_note']);
  DateTime? get createdAt => dateOrNull(raw['created_at']);
  int? get totalRwf => intOrNull(raw['total_rwf']);
  int get deliveryFeeRwf => intOf(raw['delivery_fee_rwf']);
  Json? get location => raw['location'] is Map ? asJson(raw['location']) : null;
  String get items => [for (final i in asJsonList(raw['items'])) '${intOf(i['quantity'], 1)}× ${str(i['name'])}'].join(', ');
  bool get finished => status == 'delivered' || status == 'cancelled';
}

class DeliveryBoard {
  DeliveryBoard(Json json)
      : coordinator = boolOf(json['coordinator']),
        deliveries = [for (final d in asJsonList(json['deliveries'])) KitchenDelivery(d)],
        couriers = asJsonList(json['couriers']),
        counts = {for (final e in asJson(json['counts']).entries) e.key: intOf(e.value)};

  final bool coordinator;
  final List<KitchenDelivery> deliveries;
  final List<Json> couriers;
  final Map<String, int> counts;
}

/// Only my deliveries (a courier) or every one (a coordinator).
class OnlyMine extends Notifier<bool?> {
  @override
  bool? build() => null;
  void set(bool value) => state = value;
}

final onlyMineProvider = NotifierProvider.autoDispose<OnlyMine, bool?>(OnlyMine.new);

class DeliveryBoardNotifier extends PolledNotifier<DeliveryBoard> {
  @override
  Duration? get pollInterval => const Duration(seconds: 8);

  @override
  Future<DeliveryBoard> fetch() async {
    final ws = await ref.read(workspaceProvider.future);
    final mine = ref.read(onlyMineProvider) ?? !ws.coordinatesDeliveries;
    return DeliveryBoard(asJson(await ref.read(apiClientProvider).get('/vendor/deliveries', query: mine ? {'mine': 'true'} : null)));
  }
}

final deliveryBoardProvider = AsyncNotifierProvider.autoDispose<DeliveryBoardNotifier, DeliveryBoard>(DeliveryBoardNotifier.new);

const _courier = <String, (String, Tone)>{
  'unassigned': ('No courier', Tone.neutral),
  'assigned': ('Assigned', Tone.info),
  'acknowledged': ('Accepted', Tone.info),
  'collected': ('Collected', Tone.warning),
  'in_transit': ('On the way', Tone.warning),
  'delivered': ('Delivered', Tone.success),
  'failed': ('Failed', Tone.danger),
  'customer_unavailable': ('Customer unavailable', Tone.danger),
  'returned': ('Returned', Tone.danger),
  'cancelled': ('Cancelled', Tone.neutral),
  'kitchenlink_worker': ('KitchenLink worker', Tone.info),
  'offered_to_couriers': ('Waiting for our courier', Tone.warning),
  'waiting_acceptance': ('For our couriers once accepted', Tone.neutral),
  'waiting_worker': ('Finding a worker', Tone.neutral),
};

/// The next step a courier can take (the server checks it again).
const _next = <String, List<(String, String)>>{
  'assigned': [('acknowledged', 'Accept')],
  'acknowledged': [('collected', 'I have the food')],
  'collected': [('in_transit', "I'm on my way")],
  'failed': [('in_transit', 'Try again'), ('returned', 'Brought it back')],
  'customer_unavailable': [('in_transit', 'Try again'), ('returned', 'Brought it back')],
};

/// Deliveries. A coordinator sees every delivery order and who is free, and
/// gives deliveries to the kitchen's couriers. A courier sees their own, with
/// the steps to take and the customer's code to finish.
class DeliveriesScreen extends ConsumerWidget {
  const DeliveriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(deliveryBoardProvider);
    final ws = ref.watch(workspaceProvider).value;
    final mine = ref.watch(onlyMineProvider) ?? !(ws?.coordinatesDeliveries ?? false);
    final coordinator = board.value?.coordinator ?? false;
    return Scaffold(
      appBar: AppBar(
        title: Text(coordinator ? 'Deliveries' : 'My deliveries'),
        actions: [
          if ((ws?.coordinatesDeliveries ?? false) && (ws?.can('delivery.drive') ?? false))
            TextButton(
              onPressed: () {
                ref.read(onlyMineProvider.notifier).set(!mine);
                ref.invalidate(deliveryBoardProvider);
              },
              child: Text(mine ? 'All deliveries' : 'Only mine'),
            ),
        ],
      ),
      body: AsyncBody<DeliveryBoard>(
        value: board,
        onRefresh: () => ref.read(deliveryBoardProvider.notifier).reload(silent: false),
        builder: (context, data) {
          final active = data.deliveries.where((d) => !d.finished).toList();
          final finished = data.deliveries.where((d) => d.finished).toList();
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            Text(
              data.coordinator
                  ? 'Every delivery order: KitchenLink workers and your own couriers.'
                  : 'Deliveries waiting for a courier, and the ones you took. You get an alert and an SMS for each new one.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (data.coordinator) ...[
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 2.2,
                children: [
                  StatCard(label: 'Need a courier', value: '${data.counts['unassigned'] ?? 0}', tone: (data.counts['unassigned'] ?? 0) > 0 ? Tone.warning : Tone.neutral),
                  StatCard(label: 'To pack', value: '${data.counts['to_pack'] ?? 0}'),
                  StatCard(label: 'On the road', value: '${data.counts['on_the_road'] ?? 0}'),
                  StatCard(label: 'Problems', value: '${data.counts['problems'] ?? 0}', tone: (data.counts['problems'] ?? 0) > 0 ? Tone.danger : Tone.neutral),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (active.isEmpty)
              const SizedBox(height: 280, child: EmptyState(icon: Icons.delivery_dining_outlined, title: 'No deliveries right now'))
            else
              for (final d in active) ...[_DeliveryCard(delivery: d, board: data), const SizedBox(height: 10)],
            if (finished.isNotEmpty) ...[
              const SectionHeader('Earlier today'),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final d in finished)
                  StatusChip(label: '${d.orderNumber} · ${d.status == 'delivered' ? 'delivered' : 'cancelled'}', tone: d.status == 'delivered' ? Tone.success : Tone.neutral, dense: true),
              ]),
            ],
          ]);
        },
      ),
    );
  }
}

class _DeliveryCard extends ConsumerStatefulWidget {
  const _DeliveryCard({required this.delivery, required this.board});
  final KitchenDelivery delivery;
  final DeliveryBoard board;

  @override
  ConsumerState<_DeliveryCard> createState() => _DeliveryCardState();
}

class _DeliveryCardState extends ConsumerState<_DeliveryCard> {
  String? _busy;

  Future<void> _act(String key, Future<Object?> Function() call, {String? success}) async {
    if (_busy != null) return;
    setState(() => _busy = key);
    await runAction(context, call, success: success);
    HapticFeedback.mediumImpact();
    if (mounted) setState(() => _busy = null);
    await ref.read(deliveryBoardProvider.notifier).reload();
    await ref.read(workspaceProvider.notifier).reload();
  }

  String get _path => '/vendor/orders/${widget.delivery.id}/courier';

  @override
  Widget build(BuildContext context) {
    final d = widget.delivery;
    final theme = Theme.of(context);
    final api = ref.read(apiClientProvider);
    final ws = ref.watch(workspaceProvider).value;
    final (label, tone) = _courier[d.courierStatus] ?? _courier['unassigned']!;
    final isMine = !widget.board.coordinator || d.courier != null;
    final minutesLeft = d.offerUntil == null ? null : (d.offerUntil!.difference(DateTime.now()).inSeconds / 60).ceil().clamp(0, 9999);

    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d.orderNumber, style: theme.textTheme.titleMedium),
              Text(
                '${d.byKitchen ? 'Delivered by the kitchen' : d.offerUntil != null ? 'For our couriers first' : 'KitchenLink delivery'} · ${timeAgo(d.createdAt)}',
                style: theme.textTheme.bodySmall,
              ),
            ]),
          ),
          StatusChip(label: label, tone: tone, dense: true),
        ]),
        if (d.address.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.place_outlined, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 6),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d.address, style: theme.textTheme.bodyMedium),
                if (d.landmark.isNotEmpty) Text(d.landmark, style: theme.textTheme.bodySmall),
              ]),
            ),
          ]),
        ],
        const SizedBox(height: 6),
        Text(d.items, style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (d.packing != null) StatusChip(label: d.packing == 'requested' ? 'Being packed' : 'Packed', tone: d.packing == 'requested' ? Tone.warning : Tone.success, dense: true),
          if (!d.ready) const StatusChip(label: 'Still cooking', dense: true),
          if (d.courier != null && widget.board.coordinator) StatusChip(label: str(d.courier!['name']), icon: Icons.delivery_dining_rounded, dense: true),
          if (widget.board.coordinator && d.totalRwf != null) StatusChip(label: formatRwf(d.totalRwf), dense: true),
          if (widget.board.coordinator && d.byKitchen && d.deliveryFeeRwf > 0) StatusChip(label: 'Fee ${formatRwf(d.deliveryFeeRwf)} is ours', tone: Tone.success, dense: true),
          if (minutesLeft != null) StatusChip(label: '$minutesLeft min before KitchenLink workers get it', tone: Tone.warning, dense: true),
        ]),
        if (d.lastNote.isNotEmpty) ...[const SizedBox(height: 6), Text(d.lastNote, style: theme.textTheme.bodySmall)],
        if (d.canTake) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy != null ? null : () => _act('take', () => api.post('$_path/take'), success: 'It is yours. Deliver it.'),
            icon: const Icon(Icons.delivery_dining_rounded),
            label: const Text("I'll deliver it"),
          ),
        ],
        if (widget.board.coordinator && d.canAssign && (ws?.assignsCouriers ?? false)) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: d.courier == null ? '' : str(d.courier!['staff_id']),
            decoration: InputDecoration(labelText: trn(d.byKitchen ? 'Courier' : 'Give it to one of our couriers')),
            items: [
              const DropdownMenuItem(value: '', child: Text('No courier')),
              for (final c in widget.board.couriers)
                DropdownMenuItem(
                  value: str(c['id']),
                  child: Text('${str(c['name'])}${intOf(c['active_deliveries']) > 0 ? ' (${intOf(c['active_deliveries'])} out)' : ''}'),
                ),
            ],
            onChanged: _busy != null
                ? null
                : (value) => _act('assign', () => value == null || value.isEmpty ? api.delete(_path) : api.put(_path, data: {'staff_id': value})),
          ),
        ],
        if (widget.board.coordinator && d.canRelease) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _busy != null
                ? null
                : () async {
                    final yes = await confirm(
                      context,
                      title: 'Send ${d.orderNumber} to KitchenLink delivery workers?',
                      message: d.byKitchen ? 'The delivery fee goes to them.' : 'A KitchenLink delivery worker will take it.',
                      confirmLabel: 'Send',
                    );
                    if (yes) await _act('release', () => api.post('$_path/release', data: <String, dynamic>{}));
                  },
            child: const Text('Send to KitchenLink delivery workers'),
          ),
        ],
        if (isMine && d.byKitchen && d.courier != null) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (to, text) in _next[d.courierStatus] ?? const <(String, String)>[])
              to == 'returned'
                  ? OutlinedButton(onPressed: _busy != null ? null : () => _problem(context, to), child: Text(text))
                  : FilledButton(
                      onPressed: _busy != null || (to == 'collected' && (d.packing == 'requested' || !d.ready))
                          ? null
                          : () => _act(to, () => api.patch('$_path/status', data: {'status': to})),
                      child: Text(text),
                    ),
            if (d.courierStatus == 'collected' || d.courierStatus == 'in_transit') ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF047857)),
                onPressed: () => _code(context),
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: const Text("Customer's code"),
              ),
              OutlinedButton.icon(
                onPressed: () => _problem(context, 'customer_unavailable'),
                icon: const Icon(Icons.warning_amber_rounded),
                label: const Text('Problem'),
              ),
            ],
            if (d.location != null)
              OutlinedButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${d.location!['lat']},${d.location!['lng']}'),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.navigation_outlined),
                label: const Text('Directions'),
              ),
          ]),
        ],
      ]),
    );
  }

  Future<void> _code(BuildContext context) async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Deliver ${widget.delivery.orderNumber}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Ask the customer for the 6-digit code they received. Only the right code completes the delivery.'),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textAlign: TextAlign.center,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(fontSize: 26, letterSpacing: 10, fontWeight: FontWeight.w900),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Delivered')),
        ],
      ),
    );
    if (code == null || code.length != 6 || !mounted) return;
    await _act('code', () => ref.read(apiClientProvider).post('/vendor/orders/${widget.delivery.id}/collect', data: {'pickup_code': code}), success: 'Delivered.');
  }

  Future<void> _problem(BuildContext context, String initial) async {
    var status = initial;
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text('${widget.delivery.orderNumber}: what happened?'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            if (initial != 'returned')
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'customer_unavailable', label: Text('Customer unavailable')),
                  ButtonSegment(value: 'failed', label: Text('Could not deliver')),
                ],
                selected: {status},
                onSelectionChanged: (s) => setLocal(() => status = s.first),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              maxLength: 200,
              maxLines: 3,
              decoration:  InputDecoration(hintText: trn('No answer at the gate, wrong address…')),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, note.text.trim().isNotEmpty), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _act('problem', () => ref.read(apiClientProvider).patch('$_path/status', data: {'status': status, 'note': note.text.trim()}));
  }
}
