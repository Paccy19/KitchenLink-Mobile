import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_client.dart';
import '../config/app_config.dart';
import '../../design/trusted_devices.dart';
import '../../i18n/kl_text.dart';
import '../../neighbour/neighbour_ui.dart' show nbSnack;
import '../providers.dart';

/// Opens "Signed-in devices" (the website's TrustedDevices) for a signed-in
/// kitchen (`prefix: '/vendor'`) or delivery worker (`'/driver'`), with this
/// role's own token and server. Signing out this device runs [onSignedOutHere].
Future<void> openRoleDevices(BuildContext context, WidgetRef ref, {required String prefix, required VoidCallback onSignedOutHere}) async {
  final token = await ref.read(tokenStoreProvider).read();
  if (!context.mounted) return;
  if (token == null || token.isEmpty) {
    nbSnack(context, 'Sign in first.');
    return;
  }
  final baseUrl = ref.read(apiClientProvider).dio.options.baseUrl;
  final client = ApiClient(baseUrl: baseUrl.isEmpty ? AppConfig.current.apiBaseUrl : baseUrl)..token = token;
  final navigator = Navigator.of(context, rootNavigator: true);
  await navigator.push(MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('Signed-in devices')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TrustedDevicesCard(
          client: client,
          prefix: prefix,
          onSignedOutHere: () {
            navigator.pop();
            onSignedOutHere();
          },
        ),
      ]),
    ),
  ));
}
