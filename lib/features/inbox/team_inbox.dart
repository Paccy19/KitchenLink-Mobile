import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/components.dart';
import '../../i18n/kl_text.dart';

/// The team inbox (`/vendor/inbox`): messages from the kitchen and automatic
/// alerts for this person's role: new big events and the day before, table
/// bookings an hour before, store orders, deliveries… The website's Team inbox.

/// The app route for a website link in an alert (null: stay on the inbox).
String? appRouteFor(String? link) {
  if (link == null || link.isEmpty) return null;
  final path = Uri.tryParse(link)?.path ?? '';
  const routes = {
    '/vendor-dashboard/bookings': '/bookings',
    '/vendor-dashboard/reservations': '/bookings',
    '/vendor-dashboard/floor': '/bookings',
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

final teamInboxProvider = FutureProvider.autoDispose<List<InboxItem>>((ref) async {
  final json = asJson(await ref.read(apiClientProvider).get('/vendor/inbox', query: {'limit': 50}));
  return [for (final n in asJsonList(json['items'])) InboxItem(n)];
});

/// Rings for an alert that arrived while the app is open (polls every 15 s;
/// the first load is only the baseline).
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

class TeamInboxScreen extends ConsumerWidget {
  const TeamInboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final data = ref.watch(teamInboxProvider);
    final api = ref.read(apiClientProvider);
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
        ],
      ),
      body: RefreshIndicator(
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
      ),
    );
  }
}
