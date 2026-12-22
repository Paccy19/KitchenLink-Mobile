import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart' show Json;
import '../../i18n/kl_text.dart';
import '../../neighbour/neighbour_api.dart';
import '../../neighbour/neighbour_screen.dart';
import '../../neighbour/neighbour_ui.dart' show nbSnack;
import '../providers.dart';

/// Opens My Neighbour for a signed-in kitchen or delivery worker, with this
/// role's own token (`ofk_vendor_token` / `ofk_driver_token`) and server.
/// The website's /neighbour, which works for every signed-in role.
Future<void> openRoleNeighbour(BuildContext context, WidgetRef ref, {bool kitchen = false}) async {
  final token = await ref.read(tokenStoreProvider).read();
  if (!context.mounted) return;
  if (token == null || token.isEmpty) {
    nbSnack(context, 'Sign in to message people on KitchenLink.');
    return;
  }
  final baseUrl = ref.read(apiClientProvider).dio.options.baseUrl;
  final api = NeighbourApi.forToken(token, baseUrl: baseUrl.isEmpty ? null : baseUrl);
  await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
    builder: (_) => NeighbourScreen(api: api, onOpenLink: (linkContext, item) => _openLink(linkContext, item, kitchen: kitchen)),
  ));
}

/// A kitchen chat or big event listed in the inbox: the kitchen opens its own
/// screen for it; anything of the person's customer account lives in the marketplace.
void _openLink(BuildContext context, Json item, {required bool kitchen}) {
  final url = Uri.tryParse('${item['open_url'] ?? ''}');
  if (kitchen && item['workspace'] == 'vendor' && url != null) {
    final chat = url.queryParameters['chat'];
    final request = url.queryParameters['request'];
    if (url.path == '/vendor-dashboard/messages' && chat != null) {
      context.push('/messages/$chat');
      return;
    }
    if (url.path == '/vendor-dashboard/special-deliveries' && request != null) {
      context.push('/special-deliveries/$request');
      return;
    }
  }
  nbSnack(context, item['workspace'] == 'vendor' ? 'Open this from your kitchen.' : 'Open this from the marketplace.');
}

/// The "My Neighbour" row for the kitchen's More and the delivery worker's Account.
class NeighbourTile extends ConsumerWidget {
  const NeighbourTile({super.key, this.kitchen = false});
  final bool kitchen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(Icons.people_alt_outlined, color: theme.colorScheme.primary),
      title: const Text('My Neighbour', style: TextStyle(fontWeight: FontWeight.w700)),
      subtitle: const Text('Message people on KitchenLink'),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => openRoleNeighbour(context, ref, kitchen: kitchen),
    );
  }
}
