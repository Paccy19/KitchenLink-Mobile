import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/features/modules/module_common.dart';
import 'package:kitchenlink_mobile/features/modules/shop_counts_returns.dart';
import 'package:kitchenlink_mobile/features/modules/shop_till.dart';

/// The shop's stocktake and returns screens read what the server sends:
/// counts and differences, and who may approve (can_count, can_approve, can_decide).
Widget host(Widget child, Map<String, Map<String, dynamic>> answers) => ProviderScope(
      overrides: [moduleGetProvider.overrideWith((ref, key) async => answers[key] ?? <String, dynamic>{})],
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  testWidgets('a stocktake being counted shows the system amount, the difference and Submit', (tester) async {
    await tester.pumpWidget(host(const StocktakeScreen(id: 'st1'), {
      '/vendor/store/stocktakes/st1': {
        'id': 'st1',
        'number': 'ST-0003',
        'status': 'counting',
        'can_count': true,
        'can_approve': false,
        'can_cancel': true,
        'summary': {'lines': 2, 'counted': 1, 'with_difference': 1, 'difference_value_rwf': -3300},
        'lines': [
          {'id': 'l1', 'name': 'Sugar 1 kg', 'expected': 10, 'expected_label': '10 pieces', 'counted': 7, 'difference': -3, 'difference_label': '-3 pieces'},
          {'id': 'l2', 'name': 'Rice 5 kg', 'expected': 4, 'expected_label': '4 pieces', 'counted': null, 'difference': null},
        ],
      },
    }));
    await tester.pumpAndSettle();
    expect(find.text('ST-0003'), findsOneWidget);
    expect(find.text('System: 10 pieces'), findsOneWidget);
    expect(find.text('-3 pieces'), findsOneWidget);
    expect(find.text('RWF -3,300 at cost'), findsOneWidget);
    expect(find.text('Submit for approval'), findsOneWidget);
    expect(find.text('Approve'), findsNothing, reason: 'counters do not approve');
  });

  testWidgets('a submitted stocktake shows Approve and Send back to an approver', (tester) async {
    await tester.pumpWidget(host(const StocktakeScreen(id: 'st2'), {
      '/vendor/store/stocktakes/st2': {
        'id': 'st2', 'number': 'ST-0004', 'status': 'submitted', 'can_count': false, 'can_approve': true, 'can_cancel': true,
        'summary': {'lines': 1, 'counted': 1, 'with_difference': 0},
        'lines': [{'id': 'l1', 'name': 'Tea', 'expected': 5, 'expected_label': '5 pieces', 'counted': 5, 'counted_label': '5 pieces', 'difference': 0, 'difference_label': '0 pieces'}],
      },
    }));
    await tester.pumpAndSettle();
    expect(find.text('Approve'), findsOneWidget);
    expect(find.text('Send back'), findsOneWidget);
    expect(find.text('Submit for approval'), findsNothing);
  });

  testWidgets('returns: an approver sees Approve and Refuse; others are told someone else decides', (tester) async {
    Map<String, dynamic> ret(String id, bool canDecide) => {
          'id': id, 'number': 'RT-000$id', 'order_number': 'KL-1', 'status': 'pending', 'reason': 'Sour', 'refund_rwf': 2000, 'refund_via': 'app', 'can_decide': canDecide,
          'lines': [{'id': 'x', 'name': 'Milk', 'quantity_label': '2 pieces', 'condition': 'damaged', 'refund_rwf': 2000}],
        };
    await tester.pumpWidget(host(const ReturnsTab(), {
      '/vendor/store/returns?status=pending': {'returns': [ret('1', true), ret('2', false)]},
    }));
    await tester.pumpAndSettle();
    expect(find.text('RT-0001 · KL-1'), findsOneWidget);
    expect(find.text('RWF 2,000 back through KitchenLink'), findsNWidgets(2));
    expect(find.text('Approve'), findsOneWidget);
    expect(find.text('Refuse'), findsOneWidget);
    expect(find.text('Someone allowed to approve returns (not the person who recorded it) decides.'), findsOneWidget);
  });

  testWidgets('the till: products found by name go into the sale and the total adds up', (tester) async {
    await tester.pumpWidget(host(const TillTab(), {
      '/vendor/store/products?search=mi&status=published&limit=12': {
        'products': [
          {'id': 'p1', 'name': 'Milk', 'price_rwf': 900, 'step_label': '1 piece', 'in_stock': true, 'has_variants': false},
          {'id': 'p2', 'name': 'Soap', 'has_variants': true, 'variants': [{'id': 'v1', 'name': 'Bar', 'price_rwf': 500}]},
        ],
      },
    }));
    await tester.pumpAndSettle();
    expect(find.text('Scan or add products.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Or search by name'), 'mi');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Milk'));
    await tester.tap(find.text('Soap (Bar)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('One more Milk'));
    await tester.pumpAndSettle();
    expect(find.text('RWF 2,300'), findsWidgets, reason: '2 × 900 + 500');
    expect(find.text('Complete sale · RWF 2,300'), findsOneWidget);
  });
}
