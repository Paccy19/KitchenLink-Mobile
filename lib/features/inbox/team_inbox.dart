import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/components.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import '../workspace/workspace.dart';
import '../../core/widgets/feedback.dart';

/// The team inbox (`/vendor/inbox`): messages from the kitchen and automatic
/// alerts for this person's role: new big events and the day before, table
/// bookings an hour before, store orders, deliveries… The website's Team inbox.

/// The app route for a website link in an alert (null: stay on the inbox).
String? appRouteFor(String? link) {
  if (link == null || link.isEmpty) return null;
  final path = Uri.tryParse(link)?.path ?? '';
  const routes = {
    '/vendor-dashboard/bookings': '/bookings',
    '/vendor-dashboard/reservations': '/reservations',
    '/vendor-dashboard/floor': '/floor',
    '/vendor-dashboard/kitchen': '/cooking',
    '/vendor-dashboard/service': '/service',
    '/vendor-dashboard/my-tables': '/my-tables',
    '/vendor-dashboard/packing': '/packing',
    '/vendor-dashboard/tables': '/tables',
    '/vendor-dashboard/invoices': '/invoices',
    '/vendor-dashboard/cashier': '/cashier',
    '/vendor-dashboard/inbox': '/team-queue',
    '/vendor-dashboard/team-messages': '/inbox',
    '/vendor-dashboard/deliveries': '/deliveries',
    '/vendor-dashboard/store': '/store',
    '/vendor-dashboard/programmes': '/programmes',
    '/vendor-dashboard/big-events': '/settings/events',
    '/vendor-dashboard/special-deliveries': '/special-deliveries',
    '/vendor-dashboard/orders': '/orders',
  };
  return routes[path];
}

class InboxItem {
  InboxItem(Json json)
      : id = str(json['id']),
        kind = str(json['kind']),
        type = str(json['alert_type']),
        title = str(json['title']),
        body = str(json['body']),
        link = strOrNull(json['link']),
        from = str(json['from']),
        read = boolOf(json['read']),
        at = dateOrNull(json['created_at']);

  final String id;
  final String kind;
  final String type;
  final String title;
  final String body;
  final String? link;
  final String from;
  final bool read;
  final DateTime? at;
}

/// The inbox list; [kind] '' (everything), 'message' or 'alert' (the website's filter).
final teamInboxProvider = FutureProvider.autoDispose.family<List<InboxItem>, String>((ref, kind) async {
  final json = asJson(await ref.read(apiClientProvider).get('/vendor/inbox', query: {'limit': 50, if (kind.isNotEmpty) 'kind': kind}));
  return [for (final n in asJsonList(json['items'])) InboxItem(n)];
});

/// Rings for an alert that arrived while the app is open (polls every 15 s;
/// the first load is only the baseline).
/// The list for one filter.
FutureProvider<List<InboxItem>> _list(String kind) => teamInboxProvider(kind);

class TeamAlert {
  const TeamAlert(this.item);
  final InboxItem item;
}

class TeamAlertWatcher extends Notifier<TeamAlert?> {
  final Set<String> _seen = {};
  bool _baselined = false;
  Timer? _timer;

  @override
  TeamAlert? build() {
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _check());
    ref.onDispose(() => _timer?.cancel());
    unawaited(_check());
    return null;
  }

  Future<void> _check() async {
    try {
      final json = asJson(await ref.read(apiClientProvider).get('/vendor/inbox', query: {'limit': 10}));
      if (!ref.mounted) return;
      final items = [for (final n in asJsonList(json['items'])) InboxItem(n)];
      final fresh = items.where((i) => !i.read && !_seen.contains(i.id)).toList();
      _seen.addAll(items.map((i) => i.id));
      if (!_baselined) {
        _baselined = true;
        return;
      }
      if (fresh.isNotEmpty) state = TeamAlert(fresh.first);
    } catch (_) {
      // Offline or not allowed: try again on the next tick.
    }
  }
}

final teamAlertProvider = NotifierProvider.autoDispose<TeamAlertWatcher, TeamAlert?>(TeamAlertWatcher.new);

class TeamInboxScreen extends ConsumerStatefulWidget {
  const TeamInboxScreen({super.key});

  @override
  ConsumerState<TeamInboxScreen> createState() => _TeamInboxScreenState();
}

class _TeamInboxScreenState extends ConsumerState<TeamInboxScreen> {
  /// '' everything, 'message' or 'alert' (the website's Everything / Messages / Alerts).
  String kind = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final teamInboxProvider = _list(kind);
    final data = ref.watch(teamInboxProvider);
    final api = ref.read(apiClientProvider);
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    final isStaff = asJson(ws.raw['actor'])['type'] == 'staff';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Team inbox'),
        actions: [
          TextButton(
            onPressed: () async {
              await api.post('/vendor/inbox/read-all');
              ref.invalidate(teamInboxProvider);
            },
            child: const Text('Mark all read'),
          ),
          if ((isStaff && ws.canIn('notifications.preferences')) || ws.canIn('notifications.internal'))
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'send') {
                  final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const TeamMessageComposer()));
                  if (sent == true) ref.invalidate(teamInboxProvider);
                } else {
                  await showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => const AlertPreferencesSheet());
                  ref.invalidate(teamInboxProvider);
                }
              },
              itemBuilder: (_) => [
                if (ws.canIn('notifications.internal')) const PopupMenuItem(value: 'send', child: Text('Send a message')),
                if (isStaff && ws.canIn('notifications.preferences')) const PopupMenuItem(value: 'prefs', child: Text('Alerts I get')),
              ],
            ),
        ],
      ),
      floatingActionButton: ws.canIn('notifications.internal')
          ? FloatingActionButton.extended(
              onPressed: () async {
                final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const TeamMessageComposer()));
                if (sent == true) ref.invalidate(teamInboxProvider);
              },
              icon: const Icon(Icons.send_rounded),
              label: const Text('Send a message'),
            )
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(children: [
            for (final e in const {'': 'Everything', 'message': 'Messages', 'alert': 'Alerts'}.entries)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(label: Text(e.value), selected: kind == e.key, onSelected: (_) => setState(() => kind = e.key)),
              ),
          ]),
        ),
        Expanded(child: RefreshIndicator(
        onRefresh: () async => ref.invalidate(teamInboxProvider),
        child: data.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(teamInboxProvider)),
          data: (items) => items.isEmpty
              ? const EmptyState(icon: Icons.inbox_outlined, title: 'Nothing here yet', message: 'Alerts for your role and messages from your kitchen show here.')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final n = items[i];
                    final route = appRouteFor(n.link);
                    return AppCard(
                      onTap: () async {
                        if (!n.read) unawaited(api.post('/vendor/inbox/${n.id}/read').then((_) => ref.invalidate(teamInboxProvider)).catchError((_) {}));
                        if (route != null) await context.push(route);
                      },
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(
                          n.type == 'events' ? Icons.celebration_outlined : n.type == 'reservations' ? Icons.table_restaurant_outlined : n.kind == 'message' ? Icons.chat_outlined : Icons.notifications_outlined,
                          color: n.read ? theme.colorScheme.onSurfaceVariant : theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(n.title, style: TextStyle(fontWeight: n.read ? FontWeight.w600 : FontWeight.w900)),
                            if (n.body.isNotEmpty) Text(n.body, style: theme.textTheme.bodySmall),
                            Text('${n.from.isEmpty ? '' : '${n.from} · '}${timeAgo(n.at)}', style: theme.textTheme.labelSmall),
                          ]),
                        ),
                        if (!n.read) Container(width: 8, height: 8, margin: const EdgeInsets.only(top: 6), decoration: BoxDecoration(color: theme.colorScheme.primary, shape: BoxShape.circle)),
                      ]),
                    );
                  },
                ),
        ),
      )),
      ]),
    );
  }
}


/// The website's "Send a message to the team" (`POST /vendor/inbox`):
/// everyone, or chosen roles, departments and people.
class TeamMessageComposer extends ConsumerStatefulWidget {
  const TeamMessageComposer({super.key});

  @override
  ConsumerState<TeamMessageComposer> createState() => _TeamMessageComposerState();
}

class _TeamMessageComposerState extends ConsumerState<TeamMessageComposer> {
  final title = TextEditingController();
  final body = TextEditingController();
  bool everyone = true;
  final roleIds = <String>{};
  final departmentIds = <String>{};
  final staffIds = <String>{};
  List<Json> roles = const [];
  List<Json> staff = const [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final ws = ref.read(workspaceProvider).value ?? const KitchenWorkspace();
    final api = ref.read(apiClientProvider);
    if (ws.canIn('roles.view') || ws.canIn('staff.view')) {
      api.get('/vendor/roles').then((r) {
        if (mounted) setState(() => roles = asJsonList(asJson(r)['roles']));
      }).catchError((_) {});
    }
    if (ws.canIn('staff.view')) {
      api.get('/vendor/staff').then((r) {
        if (mounted) setState(() => staff = asJsonList(asJson(r)['staff']));
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    title.dispose();
    body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => busy = true);
    try {
      await ref.read(apiClientProvider).post('/vendor/inbox', data: {
        'title': title.text.trim(),
        'body': body.text.trim(),
        'to': everyone ? {'all': true} : {'role_ids': roleIds.toList(), 'department_ids': departmentIds.toList(), 'staff_ids': staffIds.toList()},
      });
      if (mounted) {
        showSuccess(context, 'Message sent.');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _picker(String label, List<Json> list, Set<String> picked) {
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final x in list)
            FilterChip(
              label: Text(str(x['name'])),
              selected: picked.contains(str(x['id'])),
              onSelected: (on) => setState(() => on ? picked.add(str(x['id'])) : picked.remove(str(x['id']))),
            ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    return Scaffold(
      appBar: AppBar(title: const Text('Send a message to the team')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: title, autofocus: true, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Title'))),
        const SizedBox(height: 10),
        TextField(controller: body, minLines: 3, maxLines: 6, decoration: InputDecoration(labelText: trn('Message'))),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: everyone,
          onChanged: (v) => setState(() => everyone = v ?? true),
          title: const Text('Everyone in the kitchen'),
        ),
        if (!everyone) ...[
          _picker('Roles', roles, roleIds),
          _picker('Departments', ws.departments, departmentIds),
          _picker('People', staff, staffIds),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: busy || title.text.trim().isEmpty ? null : _send,
          icon: const Icon(Icons.send_rounded),
          label: const Text('Send'),
        ),
      ]),
    );
  }
}

/// "Alerts I get" for a staff member (`GET/PUT /vendor/inbox/preferences`): ticked = you get them.
class AlertPreferencesSheet extends ConsumerStatefulWidget {
  const AlertPreferencesSheet({super.key});

  @override
  ConsumerState<AlertPreferencesSheet> createState() => _AlertPreferencesSheetState();
}

class _AlertPreferencesSheetState extends ConsumerState<AlertPreferencesSheet> {
  List<Json>? types;
  Set<String> muted = {};
  Object? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    ref.read(apiClientProvider).get('/vendor/inbox/preferences').then((r) {
      final json = asJson(r);
      if (mounted) {
        setState(() {
          types = asJsonList(json['alert_types']);
          muted = stringList(json['muted']).toSet();
        });
      }
    }).catchError((Object e) {
      if (mounted) setState(() => error = e);
    });
  }

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      await ref.read(apiClientProvider).put('/vendor/inbox/preferences', data: {'muted': muted.toList()});
      if (mounted) {
        showSuccess(context, 'Saved.');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Alerts I get', style: Theme.of(context).textTheme.titleMedium),
            const Text('Ticked = you get them'),
            if (error != null) ErrorState(error: error!),
            if (types == null && error == null) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
            if (types != null)
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final t in types!)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: !muted.contains(str(t['id'])),
                      onChanged: (_) => setState(() => muted.contains(str(t['id'])) ? muted.remove(str(t['id'])) : muted.add(str(t['id']))),
                      title: Text(str(t['label'])),
                    ),
                ]),
              ),
            FilledButton(onPressed: busy || types == null ? null : _save, child: const Text('Save')),
          ]),
        ),
      );
}
