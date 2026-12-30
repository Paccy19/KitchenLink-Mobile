import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/client/screens/service_screens.dart';

// The tiles' drawn scenes move all the time, so time is stepped instead of settled.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  Future<void> show(WidgetTester tester, Widget body) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(() => ServiceSwitcher.foodChosen.value = false);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: body))));
  }

  testWidgets('home: tapping Food hides the other services until All services', (tester) async {
    await show(tester, const ServiceSwitcher(active: 'food'));
    for (final s in ['Food', 'Groceries', 'Taxi', 'Marketplace']) {
      expect(find.text(s), findsOneWidget);
    }
    expect(find.byKey(const Key('all-services')), findsNothing);

    await tester.tap(find.text('Food'));
    await settle(tester);
    expect(find.text('Food'), findsOneWidget);
    for (final s in ['Groceries', 'Taxi', 'Marketplace']) {
      expect(find.text(s), findsNothing);
    }
    expect(find.byKey(const Key('all-services')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('all-services')));
    await settle(tester);
    for (final s in ['Food', 'Groceries', 'Taxi', 'Marketplace']) {
      expect(find.text(s), findsOneWidget);
    }
  });

  testWidgets('home: the back button first shows every service again', (tester) async {
    await show(tester, const ServiceSwitcher(active: 'food'));
    await tester.tap(find.text('Food'));
    await settle(tester);
    expect(find.text('Taxi'), findsNothing);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Taxi'), findsOneWidget);
  });

  testWidgets('a service screen shows only its own tile and All services', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: ServiceSwitcher(active: 'grocery')),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(find.text('Groceries'), findsOneWidget);
    for (final s in ['Food', 'Taxi', 'Marketplace']) {
      expect(find.text(s), findsNothing);
    }
    await tester.tap(find.byKey(const Key('all-services')));
    await settle(tester);
    expect(find.text('open'), findsOneWidget, reason: 'All services goes back to the home screen');
  });
}
