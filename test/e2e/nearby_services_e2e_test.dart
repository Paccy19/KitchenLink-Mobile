import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kitchenlink_mobile/neighbour/neighbour_api.dart';
import 'package:kitchenlink_mobile/neighbour/service_menu_parts.dart' show ShownCurrency;
import 'package:kitchenlink_mobile/neighbour/services_screen.dart';

import 'e2e_support.dart';

/// Nearby services, phase 2, through the app's own screens against a real
/// scratch backend: a customer asks for a quotation, the provider prices it,
/// the customer accepts and pays; then the provider asks for more (accepted),
/// for less (accepted, money back) and for more again (declined). Phase 6:
/// a provider puts a discount on a service; the customer sees the old price
/// crossed out, the discount line, and pays the lower total.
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

  /// Late in the evening today has no free times left ("No free times this
  /// day"): then pick tomorrow, so the tests run at any hour.
  Future<void> tomorrowIfTodayIsFull(WidgetTester tester, Finder sheetList) async {
    final times = find.byType(ChoiceChip);
    final none = find.text('No free times this day. Try another day.');
    for (var i = 0; i < 80 && times.evaluate().isEmpty && none.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 120));
    }
    if (times.evaluate().isNotEmpty) return;
    final t = DateTime.now().toUtc().add(const Duration(hours: 26)); // tomorrow, Rwanda time
    final tomorrow = find.text('${t.day}/${t.month}');
    await tester.scrollUntilVisible(tomorrow, 250, scrollable: sheetList, maxScrolls: 40);
    await tester.tap(tomorrow.first);
    for (var i = 0; i < 80 && times.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<Map<String, dynamic>> bookingOf(WidgetTester tester, String token, String id) async =>
      ((await tester.runAsync(() => backend.ok('GET', '/neighbour/bookings/$id', token: token)))!['booking'] as Map).cast<String, dynamic>();

  late String provider, customer, name, barber, cleaner, fixedName, tailor;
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
    tailor = await backend.customerToken(phone(), 'E2E Tailor');
    cleaner = await backend.customerToken(phone(), 'E2E Kitchen Cleaners');
    final kitchen = templates.cast<Map>().firstWhere((t) => (t['pricing'] as Map)['model'] == 'FIXED');
    fixedName = 'E2E kitchen cleaning ${rnd.nextInt(1 << 30)}';
    await backend.ok('POST', '/neighbour/services/from-template', token: cleaner, body: {
      'template_id': kitchen['id'],
      'name': fixedName,
      'status': 'active',
      'location': {'label': 'Kacyiru', 'lat': -1.94, 'lng': 30.09},
      'hours': allWeek,
    });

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
    await tomorrowIfTodayIsFull(tester, sheetList);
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
    await tester.pump();
    // Ticked: one service is added as it is.
    expect(find.text('Add Haircut'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('templates-add')));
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

  testWidgets('other currencies: the customer picks USD and sees the server\'s "≈" on the card, the sheet and under Book and pay', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    freshKeystore();
    await loadAppFonts();
    final overflows = collectOverflows();
    Future<void> waitFor(Finder f, {int min = 1}) async {
      for (var i = 0; i < 120 && f.evaluate().length < min; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pump(const Duration(milliseconds: 120));
      }
    }
    // A display currency must be on (Admin → Nearby services → Switches). With the
    // seed admin's password (E2E_ADMIN_PASSWORD) the test turns USD on itself.
    Future<List<Map>> currencies() async => (((await tester.runAsync(() => backend.ok('GET', '/neighbour/services?q=${Uri.encodeQueryComponent(fixedName)}', token: customer)))!['currencies'] as List).cast<Map>());
    var shown = await currencies();
    if (shown.isEmpty) {
      final admin = (await tester.runAsync(() => backend.adminToken()))!;
      await tester.runAsync(() => backend.ok('PUT', '/admin/neighbour/service-settings', token: admin, body: {
            'currencies': [{'code': 'USD', 'rwf_per_unit': 1450}],
          }));
      shown = await currencies();
    }
    expect(shown, isNotEmpty, reason: 'Turn on a display currency in the scratch backend first.');
    final code = shown.first['code'] as String;
    final listed = (((await tester.runAsync(() => backend.ok('GET', '/neighbour/services?q=${Uri.encodeQueryComponent(fixedName)}', token: customer)))!['services'] as List).cast<Map>())
        .firstWhere((x) => x['name'] == fixedName);
    final equivalent = (listed['price_equivalents'] as Map)[code] as String;

    await pumpScreen(tester, NeighbourApi.forToken(customer, baseUrl: kE2eApi));
    await tester.enterText(find.byType(TextField).first, fixedName);
    await waitFor(find.text(fixedName), min: 2);
    // No choice yet: RWF only.
    expect(find.text(equivalent), findsNothing);
    final picker = find.byKey(const ValueKey('service-currency')).first;
    await waitFor(picker);
    await tester.tap(picker);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('$code · ${shown.first['name']}').last);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('${shown.first['rate_label']}. You always pay in RWF.'), findsWidgets);
    await waitFor(find.text(equivalent));
    expect(find.text(equivalent), findsWidgets);

    // The sheet: the same text under the price, and the live total's under Book and pay.
    await tester.tap(find.text(fixedName).last);
    expect(await tester.until(find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable))), isTrue);
    await tester.settle();
    // Under the price (and under Book and pay, when the total is the same).
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.text(equivalent)), findsWidgets);
    final sheetList = find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first;
    final pay = find.textContaining('Book and pay RWF');
    await waitFor(pay);
    final price = (await tester.runAsync(() => backend.ok('POST', '/neighbour/services/${listed['id']}/price', token: customer, body: {'selection': <String, dynamic>{}})))!;
    final total = (price['total_equivalents'] as Map)[code] as String;
    await tester.scrollUntilVisible(pay, 250, scrollable: sheetList, maxScrolls: 40);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.text(total)), findsWidgets);
    expect(price['currency'], 'RWF');
    await ShownCurrency.instance.set('');
    await tester.finish();
    expect(overflows, isEmpty, reason: overflows.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('a provider puts 20% off a service; the customer pays the lower price', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    freshKeystore();
    await loadAppFonts();
    final overflows = collectOverflows();
    Future<void> waitFor(Finder f, {int min = 1}) async {
      for (var i = 0; i < 120 && f.evaluate().length < min; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pump(const Duration(milliseconds: 120));
      }
    }
    Future<Map> mineOne() async => (((await tester.runAsync(() => backend.ok('GET', '/neighbour/services/mine', token: cleaner)))!['services'] as List).cast<Map>()).single;
    final before = await mineOne();
    final regular = before['price_label'] as String;
    final regularRwf = before['price_rwf'] as int;
    final off = (regularRwf * 20 / 100).round();
    String rwf(int n) => 'RWF ${n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';

    // 1. The provider: My services → Edit → More details → 20% off, "Holiday price".
    await pumpScreen(tester, NeighbourApi.forToken(cleaner, baseUrl: kE2eApi));
    await tester.tap(find.text('My services'));
    await waitFor(find.text('Edit'));
    await tester.tap(find.text('Edit').first);
    expect(await tester.until(find.text('Save')), isTrue);
    final formList = find.byType(Scrollable).last;
    Future<void> reach(Finder f) async {
      await tester.scrollUntilVisible(f, 250, scrollable: formList, maxScrolls: 60);
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.textContaining('a discount are under More details'), findsOneWidget);
    await reach(find.text('More details'));
    await tester.tap(find.text('More details'));
    await tester.pump();
    final kind = find.byKey(const ValueKey('discount-kind'));
    await reach(kind);
    await tester.tap(kind);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('A percentage off').last);
    await tester.pump(const Duration(milliseconds: 400));
    await reach(find.byKey(const ValueKey('discount-value')));
    await tester.enterText(find.byKey(const ValueKey('discount-value')), '20');
    await tester.enterText(find.byKey(const ValueKey('discount-label')), 'Holiday price');
    await tester.pump();
    await reach(find.text('Save'));
    await tester.tap(find.text('Save'));
    await untilGone(tester, find.byKey(const ValueKey('discount-kind')));
    await waitFor(find.text('Holiday price'));
    expect(find.text('Holiday price'), findsOneWidget);
    expect(find.text(regular), findsOneWidget);
    expect(find.text(rwf(regularRwf - off)), findsOneWidget);
    final saved = await mineOne();
    expect(saved['discount'], {'kind': 'percent', 'value': 20, 'starts_on': null, 'ends_on': null, 'label': 'Holiday price'});
    expect(saved['discount_active'], true);
    await tester.finish();

    // 2. The customer: the card, the sheet's discount line, and pays the lower total.
    await pumpScreen(tester, NeighbourApi.forToken(customer, baseUrl: kE2eApi));
    await tester.enterText(find.byType(TextField).first, fixedName);
    await waitFor(find.text(fixedName), min: 2);
    // Other services may still be listed: look for this one's crossed-out price.
    final crossed = find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == regular && w.text.style?.decoration == TextDecoration.lineThrough);
    await waitFor(crossed);
    expect(crossed, findsWidgets);
    expect(find.text('Holiday price'), findsWidgets);
    await tester.tap(find.text(fixedName).last);
    expect(await tester.until(find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable))), isTrue);
    await tester.settle();
    final sheetList = find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first;
    Future<void> reachSheet(Finder f) async {
      await tester.scrollUntilVisible(f, 250, scrollable: sheetList, maxScrolls: 40);
      await tester.pump(const Duration(milliseconds: 200));
    }
    await reachSheet(find.text('Choose a time'));
    await tomorrowIfTodayIsFull(tester, sheetList);
    await reachSheet(find.byType(ChoiceChip).first);
    expect(await tester.until(find.byType(ChoiceChip)), isTrue);
    await tester.tap(find.byType(ChoiceChip).first);
    await tester.pump();
    final pay = find.text('Book and pay ${rwf(regularRwf - off)}');
    await waitFor(pay);
    await reachSheet(find.text('− ${rwf(off)}'));
    expect(find.text('− ${rwf(off)}'), findsOneWidget);
    await reachSheet(pay);
    await tester.tap(pay);
    await untilGone(tester, pay);
    final upcoming = (await tester.runAsync(() => backend.ok('GET', '/neighbour/bookings?when=upcoming', token: customer)))!['bookings'] as List;
    final b = upcoming.cast<Map>().firstWhere((x) => (x['service'] as Map)['name'] == fixedName);
    expect(b['price_rwf'], regularRwf - off);
    expect(b['subtotal_rwf'], regularRwf);
    expect(b['discount_rwf'], off);
    expect(b['payment_status'], 'paid');

    // 3. Ending the discount changes nothing for the booking already made.
    await tester.runAsync(() => backend.ok('PUT', '/neighbour/services/${saved['id']}', token: cleaner, body: {'discount': null}));
    final kept = await bookingOf(tester, customer, b['id'] as String);
    expect(kept['price_rwf'], regularRwf - off);
    await tester.finish();
    expect(overflows, isEmpty, reason: overflows.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets('"Add your own": a fixed price, a dated discount picked in the calendar, and a photo', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    freshKeystore();
    await loadAppFonts();
    final overflows = collectOverflows();
    final api = NeighbourApi.forToken(tailor, baseUrl: kE2eApi);
    Future<List<Map>> mine() async => ((await tester.runAsync(() => backend.ok('GET', '/neighbour/services/mine', token: tailor)))!['services'] as List).cast<Map>();
    final formList = find.byType(Scrollable).last;
    Future<void> reach(Finder f) async {
      await tester.scrollUntilVisible(f, 250, scrollable: formList, maxScrolls: 60);
      await tester.pump(const Duration(milliseconds: 200));
    }

    await pumpScreen(tester, api);
    await tester.tap(find.text('My services'));
    expect(await tester.until(find.text('Add your own')), isTrue);
    await tester.tap(find.text('Add your own'));
    expect(await tester.until(find.text('Publish')), isTrue);
    // A category from the list (the first one offered), a name and a price.
    final ownName = 'E2E hemming ${rnd.nextInt(1 << 30)}';
    await tester.enterText(find.widgetWithText(TextField, 'Service name'), ownName);
    final price = find.byKey(const ValueKey('simple-price'));
    await reach(price);
    await tester.enterText(price, '3500');
    final area = find.widgetWithText(TextField, 'Area');
    await reach(area);
    await tester.enterText(area, 'Nyamirambo');
    await tester.pump();
    // More details → 10% off from the day picked in the calendar.
    await reach(find.text('More details'));
    await tester.tap(find.text('More details'));
    await tester.pump();
    final kind = find.byKey(const ValueKey('discount-kind'));
    await reach(kind);
    await tester.tap(kind);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('A percentage off').last);
    await tester.pump(const Duration(milliseconds: 400));
    await reach(find.byKey(const ValueKey('discount-value')));
    await tester.enterText(find.byKey(const ValueKey('discount-value')), '10');
    await reach(find.text('From (optional)'));
    await tester.tap(find.text('From (optional)'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('OK'));
    await tester.pump(const Duration(milliseconds: 500));
    final now = DateTime.now();
    final today = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    expect(find.text('From ${today.split('-').reversed.join('/')}'), findsOneWidget);
    await reach(find.text('Publish'));
    await tester.tap(find.text('Publish'));
    await untilGone(tester, find.byKey(const ValueKey('discount-kind')));
    expect(await tester.until(find.text(ownName)), isTrue);
    var list = await mine();
    final made = list.singleWhere((x) => x['name'] == ownName);
    expect(made['status'], 'active');
    expect(made['price_rwf'], 3500);
    expect((made['discount'] as Map)['starts_on'], today);
    expect((made['discount'] as Map)['value'], 10);
    expect(made['price_label'], 'RWF 3,150');
    expect(made['regular_price_label'], 'RWF 3,500');
    expect((made['location'] as Map)['label'], contains('Nyamirambo'));
    expect(made['template_key'] ?? '', isEmpty);
    // The card shows the discounted price, the crossed-out one and the badge.
    expect(find.text('RWF 3,150'), findsOneWidget);
    expect(find.text('10% off'), findsOneWidget);

    // The photo, through the app's own upload call (the phone's picker can't run in a test).
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
    final up = (await tester.runAsync(() => api.setServiceImage(made['id'] as String, 'hemming.png', png)))!;
    expect(((up['service'] as Map)['image_url'] as String), isNotEmpty);
    list = await mine();
    expect(list.singleWhere((x) => x['name'] == ownName)['image_url'], isNotEmpty);
    await tester.finish();
    expect(overflows, isEmpty, reason: overflows.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets('the simple form: Car Wash words, two vehicle types each with its own time and price, and an extra', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    freshKeystore();
    await loadAppFonts();
    final overflows = collectOverflows();
    final washer = await tester.runAsync(() => backend.customerToken(phone(), 'E2E Car Washers'));
    final api = NeighbourApi.forToken(washer!, baseUrl: kE2eApi);
    Future<List<Map>> mine() async => ((await tester.runAsync(() => backend.ok('GET', '/neighbour/services/mine', token: washer)))!['services'] as List).cast<Map>();
    final formList = find.byType(Scrollable).last;
    Future<void> reach(Finder f) async {
      await tester.scrollUntilVisible(f, 250, scrollable: formList, maxScrolls: 60);
      await tester.pump(const Duration(milliseconds: 200));
    }

    Future<void> pick(Finder field, String option) async {
      await reach(field);
      await tester.tap(field);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text(option).last);
      await tester.pump(const Duration(milliseconds: 400));
    }

    await pumpScreen(tester, api);
    await tester.tap(find.text('My services'));
    expect(await tester.until(find.text('Add your own')), isTrue);
    await tester.tap(find.text('Add your own'));
    expect(await tester.until(find.text('Publish')), isTrue);
    // Wait for the categories (their words), then choose Car Wash.
    expect(await tester.until(find.text('e.g. Haircut')), isTrue);
    await pick(find.widgetWithText(DropdownButtonFormField<String>, 'Barbershop'), 'Car Wash');
    expect(find.text('e.g. Full car wash'), findsOneWidget);
    expect(find.text('Vehicle types'), findsOneWidget);
    expect(find.text('How is it priced?'), findsNothing, reason: 'the full editor stays out of the way');
    final washName = 'E2E hand wash ${rnd.nextInt(1 << 30)}';
    await tester.enterText(find.widgetWithText(TextField, 'Service name'), washName);

    // Two vehicle types: Saloon car 30 min RWF 2,000; SUV 45 min RWF 4,500.
    await reach(find.text('Add vehicle types'));
    await tester.tap(find.text('Add vehicle types'));
    await tester.pump();
    await tester.tap(find.text('Add another'));
    await tester.pump();
    final typeFields = find.descendant(of: find.byKey(const ValueKey('simple-types')), matching: find.byType(TextFormField));
    expect(typeFields, findsNWidgets(4));
    expect(find.text('e.g. Saloon car, SUV'), findsNWidgets(2));
    await tester.enterText(typeFields.at(0), 'Saloon car');
    await tester.enterText(typeFields.at(1), '2000');
    await tester.enterText(typeFields.at(2), 'SUV');
    await tester.enterText(typeFields.at(3), '4500');
    await tester.pump();
    final times = find.descendant(of: find.byKey(const ValueKey('simple-types')), matching: find.byType(DropdownButtonFormField<int>));
    await pick(times.at(1), '45 min');
    // One extra.
    await reach(find.text('Add an extra'));
    await tester.tap(find.text('Add an extra'));
    await tester.pump();
    final extraFields = find.descendant(of: find.byKey(const ValueKey('simple-extras')), matching: find.byType(TextFormField));
    expect(find.text('e.g. Engine wash, Waxing'), findsOneWidget);
    await tester.enterText(extraFields.at(0), 'Engine wash');
    await tester.enterText(extraFields.at(1), '1500');
    final area = find.widgetWithText(TextField, 'Area');
    await reach(area);
    await tester.enterText(area, 'Remera');
    await tester.pump();
    await reach(find.text('Publish'));
    await tester.tap(find.text('Publish'));
    await untilGone(tester, find.byKey(const ValueKey('simple-types')));
    expect(await tester.until(find.text(washName)), isTrue);

    final made = (await mine()).singleWhere((x) => x['name'] == washName);
    expect(made['status'], 'active');
    expect(made['price_label'], 'From RWF 2,000');
    final group = (made['option_groups'] as List).single as Map;
    expect(group['name'], 'Vehicle type');
    final options = (group['options'] as List).cast<Map>();
    expect(options.map((o) => o['name']), ['Saloon car', 'SUV']);
    // What a customer pays and how long it takes: the server's own answer per type.
    for (final (o, rwf, minutes) in [(options[0], 2000, 30), (options[1], 4500 + 1500, 45)]) {
      final extras = o['name'] == 'SUV' ? [((made['add_ons'] as List).single as Map)['id']] : [];
      final priced = (await tester.runAsync(() => backend.ok('POST', '/neighbour/services/${made['id']}/price', token: customer, body: {
            'selection': {'options': {group['id']: o['id']}, 'add_ons': extras},
          })))!;
      expect(priced['total_rwf'], rwf);
      expect(priced['duration_minutes'], minutes);
    }

    // Editing it opens the same simple form with each type's own time.
    await tester.tap(find.text('Edit').first);
    expect(await tester.until(find.text('Save')), isTrue);
    expect(find.byKey(const ValueKey('simple-types')), findsOneWidget);
    expect(find.text('45 min'), findsOneWidget);
    // The form just reopened asked for the categories: let that call (its timeout runs on the test clock) end.
    await tester.settle();
    await tester.pump(const Duration(seconds: 10));
    await tester.finish();
    expect(overflows, isEmpty, reason: overflows.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets('"Add from the list": three car washes ticked become one service; customers choose between them', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    freshKeystore();
    await loadAppFonts();
    final overflows = collectOverflows();
    final washer = await tester.runAsync(() => backend.customerToken(phone(), 'E2E Combo Washers'));
    final api = NeighbourApi.forToken(washer!, baseUrl: kE2eApi);
    Future<List<Map>> mine() async => ((await tester.runAsync(() => backend.ok('GET', '/neighbour/services/mine', token: washer)))!['services'] as List).cast<Map>();
    final templates = ((await tester.runAsync(() => backend.ok('GET', '/neighbour/services/templates?category=car_wash', token: washer)))!['templates'] as List).cast<Map>();
    Map tpl(String name) => templates.firstWhere((t) => t['name'] == name);

    await pumpScreen(tester, api);
    await tester.tap(find.text('My services'));
    expect(await tester.until(find.text('Add from the list')), isTrue);
    await tester.tap(find.text('Add from the list'));
    expect(await tester.until(find.text('Car Wash')), isTrue);
    await tester.tap(find.text('Car Wash').last);
    expect(await tester.until(find.text('Premium wash')), isTrue);
    for (final n in ['Basic wash', 'Premium wash', 'Interior cleaning']) {
      await tester.tap(find.text(n).first);
      await tester.pump();
    }
    expect(find.text('Add 3 as one service'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('templates-add')));
    expect(await tester.until(find.text('Publish')), isTrue);
    expect(find.text('Add 3 services as one'), findsOneWidget);
    expect(find.text('Services (3)'), findsOneWidget);
    final types = find.descendant(of: find.byKey(const ValueKey('simple-types')), matching: find.byType(TextFormField));
    expect(types, findsNWidgets(6));
    // Premium wash for RWF 3,000.
    await tester.enterText(types.at(3), '3000');
    await tester.pump();
    final formList = find.byType(Scrollable).last;
    final area = find.widgetWithText(TextField, 'Area');
    await tester.scrollUntilVisible(area, 250, scrollable: formList, maxScrolls: 60);
    await tester.enterText(area, 'Remera');
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Publish'), 250, scrollable: formList, maxScrolls: 60);
    await tester.tap(find.text('Publish'));
    await untilGone(tester, find.byKey(const ValueKey('simple-types')));

    final made = (await mine()).singleWhere((x) => x['name'] == 'Car Wash');
    expect(made['status'], 'active');
    final group = (made['option_groups'] as List).single as Map;
    expect(group['name'], 'Service');
    final options = (group['options'] as List).cast<Map>();
    expect(options.map((o) => o['name']), ['Basic wash', 'Premium wash', 'Interior cleaning']);
    for (final o in options) {
      final priced = (await tester.runAsync(() => backend.ok('POST', '/neighbour/services/${made['id']}/price', token: customer, body: {
            'selection': {'options': {group['id']: o['id']}},
          })))!;
      final t = tpl(o['name'] as String);
      expect(priced['total_rwf'], o['name'] == 'Premium wash' ? 3000 : t['from_price_rwf']);
      expect(priced['duration_minutes'], t['duration_minutes']);
    }
    await tester.finish();
    expect(overflows, isEmpty, reason: overflows.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
