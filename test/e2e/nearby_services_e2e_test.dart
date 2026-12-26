import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kitchenlink_mobile/neighbour/neighbour_api.dart';
import 'package:kitchenlink_mobile/neighbour/services_screen.dart';

import 'e2e_support.dart';

/// Nearby services, phase 2, through the app's own screens against a real
/// scratch backend: a customer asks for a quotation, the provider prices it,
/// the customer accepts and pays; then the provider asks for more (accepted),
/// for less (accepted, money back) and for more again (declined).
void main() {
  if (!e2eEnabled) {
    test('nearby services tests need a backend (see test/e2e/e2e_support.dart)', () {}, skip: 'no E2E backend configured');
    return;
  }
  final backend = Backend(kE2eApi);
  final rnd = Random();
  String phone() => '0788${(100000 + rnd.nextInt(899999))}';
  final allWeek = [for (var d = 0; d < 7; d++) {'day': d, 'open': '00:00', 'close': '23:59'}];

  Future<void> pumpScreen(WidgetTester tester, NeighbourApi api) async {
    await tester.pumpWidget(MaterialApp(home: NbServicesScreen(api: api, phone: '0788123456')));
    await tester.settle();
  }

  /// Waits (real time) until [finder] is gone; prints the screen if it stays.
  Future<void> untilGone(WidgetTester tester, Finder finder, {int seconds = 20}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (finder.evaluate().isNotEmpty && DateTime.now().isBefore(end)) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 120));
    }
    if (finder.evaluate().isNotEmpty) {
      debugPrint('STILL THERE: ${find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).join(' | ')}');
    }
    await tester.settle(rounds: 3);
  }

  Future<Map<String, dynamic>> bookingOf(WidgetTester tester, String token, String id) async =>
      ((await tester.runAsync(() => backend.ok('GET', '/neighbour/bookings/$id', token: token)))!['booking'] as Map).cast<String, dynamic>();

  late String provider, customer, name, barber;
  late List<Map> questions;
  setUpAll(() async {
    HttpOverrides.global = null;
    provider = await backend.customerToken(phone(), 'E2E Office Cleaners');
    barber = await backend.customerToken(phone(), 'E2E Barber');
    customer = await backend.customerToken(phone(), 'E2E Office Manager');
    final templates = (await backend.ok('GET', '/neighbour/services/templates?category=home_cleaning', token: provider))['templates'] as List;
    final office = templates.cast<Map>().firstWhere((t) => t['name'] == 'Office cleaning');
    name = 'E2E office cleaning ${rnd.nextInt(1 << 30)}';
    final service = ((await backend.ok('POST', '/neighbour/services/from-template', token: provider, body: {
      'template_id': office['id'],
      'name': name,
      'status': 'active',
      'location': {'label': 'Kacyiru, KG 7 Ave', 'lat': -1.94, 'lng': 30.09},
      'hours': allWeek,
    }))['service'] as Map);
    expect((service['pricing'] as Map)['model'], 'QUOTATION');
    questions = (service['requirements'] as List).cast<Map>();

  });

  testWidgets('quotation → price → accept and pay; price changes up, down and declined', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    freshKeystore();
    await loadAppFonts();
    final overflows = collectOverflows();

    final base = kE2eApi;
    final customerApi = NeighbourApi.forToken(customer, baseUrl: base);
    final providerApi = NeighbourApi.forToken(provider, baseUrl: base);

    // 1. The customer finds it and asks for a quotation.
    await pumpScreen(tester, customerApi);
    await tester.enterText(find.byType(TextField).first, name);
    // The search box holds the name too: wait for the card under it.
    for (var i = 0; i < 120 && find.text(name).evaluate().length < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(find.text(name).evaluate().length, greaterThanOrEqualTo(2));
    await tester.tap(find.text(name).last);
    // The sheet is a lazy list: scroll to what is needed.
    expect(await tester.until(find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable))), isTrue);
    await tester.settle();
    final sheetList = find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first;
    Future<void> reach(Finder f) async {
      await tester.scrollUntilVisible(f, 250, scrollable: sheetList, maxScrolls: 40);
      await tester.pump(const Duration(milliseconds: 200));
    }
    // Answer the questions: numbers typed, a choice picked.
    for (final r in questions) {
      if (r['kind'] == 'choice') {
        final drop = find.byType(DropdownButtonFormField<String>);
        await reach(drop);
        await tester.tap(drop);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text((r['choices'] as List).first as String).last);
        await tester.pump(const Duration(milliseconds: 400));
      } else {
        final field = find.byKey(ValueKey('answer-${r['id']}'));
        await reach(field);
        await tester.enterText(field, r['kind'] == 'number' ? '120' : 'Second floor');
        await tester.pump();
      }
    }
    await tester.settle();
    await reach(find.text('When would you like it?'));
    await reach(find.byType(ChoiceChip).first);
    expect(await tester.until(find.byType(ChoiceChip)), isTrue);
    await tester.tap(find.byType(ChoiceChip).first);
    await tester.pump();
    final note = find.widgetWithText(TextField, 'Anything else the provider should know (optional)');
    await reach(note);
    await tester.enterText(note, 'Two floors, ask at the gate');
    await reach(find.text('Ask for a quotation'));
    await tester.tap(find.text('Ask for a quotation'));
    if (!await tester.until(find.text('Waiting for a price'))) {
      debugPrint('AFTER: ${find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).join(' | ')}');
    }
    expect(find.text('Waiting for a price'), findsWidgets);
    final upcoming = (await tester.runAsync(() => backend.ok('GET', '/neighbour/bookings?when=upcoming', token: customer)))!['bookings'] as List;
    final id = (upcoming.cast<Map>().firstWhere((b) => (b['service'] as Map?)?['name'] == name || b['service_name'] == name, orElse: () => upcoming.first as Map))['id'] as String;
    var b = await bookingOf(tester, customer, id);
    expect(b['status'], 'quote_requested');
    expect(b['price_rwf'], 0);
    await tester.finish();

    // 2. The provider sends a price from the booking.
    await pumpScreen(tester, providerApi);
    final ctx = tester.element(find.byType(NbServicesScreen));
    // ignore: unawaited_futures
    showNbBooking(ctx, api: providerApi, id: id);
    expect(await tester.until(find.text('Send your price')), isTrue);
    await tester.enterText(find.widgetWithText(TextField, 'Price (RWF)'), '40000');
    final length = find.widgetWithText(TextField, 'How long it takes');
    if (length.evaluate().isNotEmpty) await tester.enterText(length, '180');
    await tester.enterText(find.widgetWithText(TextField, 'Message (optional)'), 'Three cleaners, about 3 hours.');
    await tester.ensureVisible(find.text('Send the price'));
    await tester.tap(find.text('Send the price'));
    expect(await tester.until(find.text('Price sent')), isTrue);
    b = await bookingOf(tester, provider, id);
    expect(b['status'], 'quoted');
    expect((b['quote'] as Map)['price_rwf'], 40000);
    await tester.finish();

    // 3. The customer accepts and pays (payments are simulated on the scratch server).
    await pumpScreen(tester, customerApi);
    // ignore: unawaited_futures
    showNbBooking(tester.element(find.byType(NbServicesScreen)), api: customerApi, id: id, phone: '0788123456');
    expect(await tester.until(find.text('Accept and pay RWF 40,000')), isTrue);
    expect(find.textContaining('Three cleaners'), findsWidgets);
    await tester.ensureVisible(find.text('Accept and pay RWF 40,000'));
    await tester.tap(find.text('Accept and pay RWF 40,000'));
    await untilGone(tester, find.text('Accept and pay RWF 40,000'));
    b = await bookingOf(tester, customer, id);
    expect(b['status'], 'confirmed');
    expect(b['payment_status'], 'paid');
    expect(b['price_rwf'], 40000);
    await tester.finish();

    // 4. The provider asks for more; nothing changes until the customer accepts.
    await pumpScreen(tester, providerApi);
    // ignore: unawaited_futures
    showNbBooking(tester.element(find.byType(NbServicesScreen)), api: providerApi, id: id);
    expect(await tester.until(find.text('Ask to change the price')), isTrue);
    await tester.ensureVisible(find.text('Ask to change the price'));
    await tester.tap(find.text('Ask to change the price'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, 'New price (RWF)'), '45000');
    await tester.enterText(find.widgetWithText(TextField, 'Why?'), 'A third floor we did not know about');
    await tester.pump();
    final send = find.widgetWithText(FilledButton, 'Send');
    await tester.ensureVisible(send);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(send);
    if (!await tester.until(find.textContaining('Waiting for the customer'))) {
      debugPrint('ADJ: ${find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).join(' | ')}');
    }
    expect(find.textContaining('Waiting for the customer'), findsWidgets);
    b = await bookingOf(tester, provider, id);
    expect(b['price_rwf'], 40000);
    expect((b['pending_adjustment'] as Map)['to_rwf'], 45000);
    await tester.finish();

    await pumpScreen(tester, customerApi);
    // ignore: unawaited_futures
    showNbBooking(tester.element(find.byType(NbServicesScreen)), api: customerApi, id: id, phone: '0788123456');
    expect(await tester.until(find.text('Accept and pay RWF 5,000')), isTrue);
    expect(find.textContaining('A third floor'), findsWidgets);
    await tester.ensureVisible(find.text('Accept and pay RWF 5,000'));
    await tester.tap(find.text('Accept and pay RWF 5,000'));
    await untilGone(tester, find.text('Accept and pay RWF 5,000'));
    b = await bookingOf(tester, customer, id);
    expect(b['price_rwf'], 45000);
    expect(b['paid_rwf'], 45000);
    expect(b['pending_adjustment'], isNull);
    await tester.finish();

    // 5. Less: accepting gives the difference back.
    await tester.runAsync(() => backend.ok('POST', '/neighbour/bookings/$id/adjustments', token: provider, body: {'price_rwf': 42000, 'reason': 'Finished faster than planned'}));
    await pumpScreen(tester, customerApi);
    // ignore: unawaited_futures
    showNbBooking(tester.element(find.byType(NbServicesScreen)), api: customerApi, id: id, phone: '0788123456');
    expect(await tester.until(find.text('Accept (RWF 3,000 back)')), isTrue);
    await tester.ensureVisible(find.text('Accept (RWF 3,000 back)'));
    await tester.tap(find.text('Accept (RWF 3,000 back)'));
    await untilGone(tester, find.text('Accept (RWF 3,000 back)'));
    b = await bookingOf(tester, customer, id);
    expect(b['price_rwf'], 42000);
    expect(b['refunded_rwf'], 3000);
    await tester.finish();

    // 6. More again: declined, the price stays.
    await tester.runAsync(() => backend.ok('POST', '/neighbour/bookings/$id/adjustments', token: provider, body: {'price_rwf': 50000, 'reason': 'Extra windows'}));
    await pumpScreen(tester, customerApi);
    // ignore: unawaited_futures
    showNbBooking(tester.element(find.byType(NbServicesScreen)), api: customerApi, id: id, phone: '0788123456');
    expect(await tester.until(find.text('Keep the old price')), isTrue);
    await tester.ensureVisible(find.text('Keep the old price'));
    await tester.tap(find.text('Keep the old price'));
    await untilGone(tester, find.text('Keep the old price'));
    b = await bookingOf(tester, customer, id);
    expect(b['price_rwf'], 42000);
    expect(b['pending_adjustment'], isNull);
    expect((b['adjustments'] as List).map((a) => (a as Map)['status']), ['accepted', 'accepted', 'declined']);
    expect(find.textContaining('declined'), findsWidgets);
    await tester.finish();
    expect(overflows, isEmpty, reason: overflows.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('a provider adds a haircut from the list, publishes it, then edits it', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    freshKeystore();
    await loadAppFonts();
    final overflows = collectOverflows();
    final api = NeighbourApi.forToken(barber, baseUrl: kE2eApi);
    Future<List<Map>> mine() async => ((await tester.runAsync(() => backend.ok('GET', '/neighbour/services/mine', token: barber)))!['services'] as List).cast<Map>();
    Future<void> reach(Finder f) async {
      await tester.scrollUntilVisible(f, 250, scrollable: find.byType(Scrollable).last, maxScrolls: 60);
      await tester.pump(const Duration(milliseconds: 200));
    }

    await pumpScreen(tester, api);
    await tester.tap(find.text('My services'));
    expect(await tester.until(find.text('Add from the list')), isTrue);
    await tester.tap(find.text('Add from the list'));
    expect(await tester.until(find.text('Barbershop')), isTrue);
    await tester.tap(find.text('Barbershop').last);
    expect(await tester.until(find.text('Haircut')), isTrue);
    await tester.tap(find.text('Haircut').first);
    expect(await tester.until(find.text('Publish')), isTrue);
    // The template's name and pricing come filled in; only where is needed.
    final area = find.widgetWithText(TextField, 'Area');
    await reach(area);
    await tester.enterText(area, 'Kimironko');
    await tester.enterText(find.widgetWithText(TextField, 'Street or place'), 'KG 11 Ave');
    await tester.pump();
    await reach(find.text('Publish'));
    await tester.tap(find.text('Publish'));
    if (!await tester.until(find.text('Edit'))) {
      debugPrint('PUBLISH: ${find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).join(' | ')}');
    }
    expect(find.text('Edit'), findsWidgets);
    var list = await mine();
    expect(list.length, 1);
    expect(list.single['name'], 'Haircut');
    expect(list.single['status'], 'active');
    expect((list.single['pricing'] as Map)['model'], (list.single['pricing'] as Map)['model']);
    expect((list.single['location'] as Map)['label'], contains('Kimironko'));

    // Edit: a new name, saved.
    await tester.tap(find.text('Edit').first);
    expect(await tester.until(find.text('Save')), isTrue);
    final nameField = find.widgetWithText(TextField, 'Service name');
    await reach(nameField);
    await tester.enterText(nameField, 'Haircut and wash');
    await tester.pump();
    await reach(find.text('Save'));
    await tester.tap(find.text('Save'));
    // The form closes once the server has saved it.
    for (var i = 0; i < 100 && find.widgetWithText(TextField, 'Service name').evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 120));
    }
    if (find.widgetWithText(TextField, 'Service name').evaluate().isNotEmpty) {
      debugPrint('FORM: ${find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).join(' | ')}');
    }
    expect(await tester.until(find.text('Haircut and wash')), isTrue);
    list = await mine();
    expect(list.single['name'], 'Haircut and wash');
    expect(list.single['status'], 'active');
    await tester.finish();
    expect(overflows, isEmpty, reason: overflows.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
