import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/root/role_switcher.dart';

void main() {
  test('a remembered role is read back, and anything unknown means the marketplace', () {
    expect(AppRole.parse('driver'), AppRole.driver);
    expect(AppRole.parse('vendor'), AppRole.vendor);
    expect(AppRole.parse(null), AppRole.marketplace);
    expect(AppRole.parse('nonsense'), AppRole.marketplace);
  });

  test('the app opens on the homepage unless the remembered role is still signed in', () async {
    FlutterSecureStorage.setMockInitialValues({'ofk_app_role': 'driver'});
    expect(await const RoleStore().read(), AppRole.marketplace);
    FlutterSecureStorage.setMockInitialValues({'ofk_app_role': 'driver', 'ofk_driver_token': 't'});
    expect(await const RoleStore().read(), AppRole.driver);
    FlutterSecureStorage.setMockInitialValues({'ofk_app_role': 'vendor', 'ofk_vendor_token': ''});
    expect(await const RoleStore().read(), AppRole.marketplace);
    FlutterSecureStorage.setMockInitialValues({'ofk_app_role': 'admin', 'ofk_admin_token': 'a'});
    expect(await const RoleStore().read(), AppRole.admin);
    FlutterSecureStorage.setMockInitialValues({});
    expect(await const RoleStore().read(), AppRole.marketplace);
  });

  Future<List<AppRole>> pumpChooser(WidgetTester tester, {Future<void> Function()? onCustomerSignIn}) async {
    final opened = <AppRole>[];
    await tester.pumpWidget(RoleSwitcher(
      current: AppRole.marketplace,
      open: opened.add,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSignInChooser(context, onCustomerSignIn: onCustomerSignIn ?? () async {}),
              child: const Text('Sign in'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    return opened;
  }

  testWidgets('Sign in offers the same three roles as the website (no public Admin)', (tester) async {
    await pumpChooser(tester);
    expect(find.text('How do you want to sign in?'), findsOneWidget);
    for (final role in ['Customer', 'Vendor', 'Delivery Worker']) {
      expect(find.text(role), findsOneWidget);
    }
    // Admins sign in from Customer with their verified phone.
    expect(find.text('Admin'), findsNothing);
  });

  testWidgets('choosing Delivery Worker opens the delivery worker sign-in', (tester) async {
    final opened = await pumpChooser(tester);
    await tester.tap(find.text('Delivery Worker'));
    await tester.pumpAndSettle();
    expect(opened, [AppRole.driver]);
    expect(find.text('How do you want to sign in?'), findsNothing);
  });

  testWidgets('choosing Vendor opens the vendor sign-in', (tester) async {
    final opened = await pumpChooser(tester);
    await tester.tap(find.text('Vendor'));
    await tester.pumpAndSettle();
    expect(opened, [AppRole.vendor]);
  });

  testWidgets('choosing Customer opens customer sign-in without changing role', (tester) async {
    var customerSignInOpened = false;
    final opened = await pumpChooser(tester, onCustomerSignIn: () async => customerSignInOpened = true);
    await tester.tap(find.text('Customer'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(customerSignInOpened, isTrue);
  });

  testWidgets('"Join KitchenLink" asks what to sign up for, and a kitchen sign-up opens its form', (tester) async {
    final opened = <AppRole>[];
    final went = <String>[];
    await tester.pumpWidget(RoleSwitcher(
      current: AppRole.marketplace,
      open: opened.add,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSignInChooser(
                context,
                onCustomerSignIn: () async {},
                onJoin: () => showJoinChooser(
                  context,
                  onCustomer: () async => went.add('customer'),
                  onTaxiDriver: () async => went.add('taxi'),
                  onHost: () async => went.add('host'),
                ),
              ),
              child: const Text('Sign in'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    // No more "Sell your food": one Join KitchenLink.
    expect(find.textContaining('Sell your food, manage'), findsNothing);
    await tester.tap(find.text('Join KitchenLink'));
    await tester.pumpAndSettle();
    expect(find.text('What would you like to sign up for?'), findsOneWidget);
    for (final choice in ['Order food and shop', 'Restaurant or shop', 'Delivery worker', 'Taxi driver', 'Host']) {
      expect(find.text(choice), findsOneWidget);
    }
    await tester.tap(find.text('Host'));
    await tester.pumpAndSettle();
    expect(went, ['host']);

    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Join KitchenLink'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restaurant or shop'));
    await tester.pumpAndSettle();
    expect(opened, [AppRole.vendor]);
    // The kitchen's sign-in screen takes this once and opens its sign-up form.
    expect(JoinIntent.take(AppRole.driver), isFalse);
    expect(JoinIntent.take(AppRole.vendor), isTrue);
    expect(JoinIntent.take(AppRole.vendor), isFalse);
  });

  testWidgets('"Other ways to sign in" goes back to the marketplace', (tester) async {
    final opened = <AppRole>[];
    await tester.pumpWidget(RoleSwitcher(
      current: AppRole.driver,
      open: opened.add,
      child: const MaterialApp(home: Scaffold(body: OtherSignInButton())),
    ));
    await tester.tap(find.text('Other ways to sign in'));
    expect(opened, [AppRole.marketplace]);
  });

  testWidgets('a delivery worker visiting the marketplace gets one tap back to deliveries', (tester) async {
    final opened = <AppRole>[];
    await tester.pumpWidget(RoleSwitcher(
      current: AppRole.marketplace,
      returnTo: AppRole.driver,
      open: opened.add,
      child: const MaterialApp(home: Scaffold(floatingActionButton: ReturnToRoleButton())),
    ));
    expect(find.text('Back to deliveries'), findsOneWidget);
    await tester.tap(find.text('Back to deliveries'));
    expect(opened, [AppRole.driver]);
  });

  testWidgets('a kitchen visiting the marketplace is offered its kitchen back', (tester) async {
    await tester.pumpWidget(RoleSwitcher(
      current: AppRole.marketplace,
      returnTo: AppRole.vendor,
      open: (_) {},
      child: const MaterialApp(home: Scaffold(floatingActionButton: ReturnToRoleButton())),
    ));
    expect(find.text('Back to my kitchen'), findsOneWidget);
  });

  testWidgets('nobody visiting means no way-back button', (tester) async {
    await tester.pumpWidget(RoleSwitcher(
      current: AppRole.marketplace,
      open: (_) {},
      child: const MaterialApp(home: Scaffold(body: ReturnToRoleButton())),
    ));
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  test('visiting the marketplace is a visit when the app supports it, else a plain switch', () {
    var visited = 0;
    final opened = <AppRole>[];
    RoleSwitcher(current: AppRole.driver, open: opened.add, onVisitMarketplace: () => visited++, child: const SizedBox())
        .visitMarketplace();
    expect(visited, 1);
    expect(opened, isEmpty);

    RoleSwitcher(current: AppRole.driver, open: opened.add, child: const SizedBox()).visitMarketplace();
    expect(opened, [AppRole.marketplace]);
  });

  testWidgets('a sign-in screen on its own shows no back button', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: OtherSignInButton())));
    expect(find.text('Other ways to sign in'), findsNothing);
  });
}
