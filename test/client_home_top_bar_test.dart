import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/client/location.dart';
import 'package:kitchenlink_mobile/client/widgets/home_style.dart';

void main() {
  testWidgets('the home top bar has a My Neighbour button, as the website header does', (tester) async {
    var opened = 0;
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HomeTopBar(location: ClientLocation(), onLocation: () {}, onTheme: () {}, unreadNotifications: 3, onNotifications: () {}, onNeighbour: () => opened++),
      ),
    ));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('header-neighbour')));
    expect(opened, 1);
  });

  testWidgets('without onNeighbour there is no button', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: HomeTopBar(location: ClientLocation(), onLocation: () {}, onTheme: () {})),
    ));
    expect(find.byKey(const ValueKey('header-neighbour')), findsNothing);
  });
}
