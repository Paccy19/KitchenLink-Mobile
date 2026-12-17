// Kitchen side of the host programme (the website's VendorHostsPage): what
// hosts earned (paid from the business's balance), partnership requests with
// accept / decline, and events the restaurant approves.
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/core/config/app_config.dart';
import 'package:kitchenlink_mobile/core/network/api_client.dart';
import 'package:kitchenlink_mobile/core/providers.dart';
import 'package:kitchenlink_mobile/core/storage/token_store.dart';
import 'package:kitchenlink_mobile/features/hosts/hosts_screen.dart';
import 'package:kitchenlink_mobile/features/wallet/models/wallet.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.route);
  final ResponseBody Function(RequestOptions) route;
  final List<RequestOptions> log = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? body, Future<void>? cancel) async {
    log.add(options);
    return route(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) =>
    ResponseBody.fromString(jsonEncode(body), status, headers: {Headers.contentTypeHeader: ['application/json']});

void main() {
  testWidgets('shows what hosts earned, and declines a request after asking', (tester) async {
    final adapter = _Adapter((options) {
      final path = options.path;
      if (path.endsWith('/vendor/host/partners')) {
        return _json({
          'partnerships': [
            {'id': 'p1', 'host_name': 'Grace Host', 'status': 'pending_vendor', 'terms': {'referral_type': 'percent', 'referral_amount': 10}},
            {'id': 'p2', 'host_name': 'Eric Host', 'status': 'active', 'terms': {'referral_type': 'fixed', 'referral_amount': 500}},
          ],
        });
      }
      if (path.endsWith('/vendor/host/events')) {
        return _json({
          'events': [
            {'id': 'e1', 'title': 'Birthday lunch', 'host_name': 'Eric Host', 'status': 'pending_restaurant_approval', 'expected_attendance': 30, 'scheduled_for': '2027-01-10T10:00:00Z'},
          ],
        });
      }
      if (path.endsWith('/vendor/host/earnings')) {
        return _json({
          'summary': {'paid_from_balance_rwf': 14000, 'owed_rwf': 5000, 'referral_count': 2, 'referral_rwf': 2000, 'events_count': 1, 'events_rwf': 12000},
          'earnings': [
            {'id': 'h1', 'host_name': 'Eric Host', 'source_type': 'event_hosting', 'amount_rwf': 12000, 'status': 'available'},
          ],
        });
      }
      if (path.endsWith('/decline')) return _json({'partnership': {'id': 'p1', 'status': 'rejected'}});
      return _json({}, 404);
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))..httpClientAdapter = adapter;
    final container = ProviderContainer(overrides: [
      tokenStoreProvider.overrideWithValue(MemoryTokenStore('vendor-token')),
      apiClientProvider.overrideWith((ref) => ApiClient(config: const AppConfig(apiBaseUrl: 'http://test/api/v1'), dio: dio)),
    ]);
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(420, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: HostsScreen())));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('Paid from your balance'), findsOneWidget);
    expect(find.text('RWF 14,000'), findsOneWidget);
    expect(find.text('Still to pay'), findsOneWidget);
    expect(find.text('RWF 5,000'), findsOneWidget);
    expect(find.text('Grace Host'), findsOneWidget);
    expect(find.text('Wants to partner with you · 10% of each order'), findsOneWidget);
    expect(find.text('Active · RWF 500 per order'), findsOneWidget);
    expect(find.text('Birthday lunch'), findsOneWidget);
    expect(find.text('Eric Host · Event · RWF 12,000 · Owed to the host'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Decline'));
    await tester.pumpAndSettle();
    expect(find.text('Decline Grace Host?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Decline'));
    await tester.pumpAndSettle();
    expect(adapter.log.where((o) => o.method == 'POST' && o.path.endsWith('/vendor/host/partners/p1/decline')), hasLength(1));
  });

  test('the kitchen wallet reads what went to hosts', () {
    expect(Wallet.fromJson({'paid_to_hosts_rwf': 14000}).paidToHostsRwf, 14000);
    expect(Wallet.fromJson({}).paidToHostsRwf, 0);
  });
}
