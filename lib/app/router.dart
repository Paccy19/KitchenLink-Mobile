import '../features/attendance/attendance_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/application/session.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/auth/presentation/register_screen.dart';
import '../features/auth/presentation/status_screens.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/orders/presentation/order_detail_screen.dart';
import '../features/orders/presentation/orders_screen.dart';
import '../features/chat/presentation/chat_screens.dart';
import '../features/menu/presentation/menu_form_screen.dart';
import '../features/menu/presentation/menu_screen.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/promotions/presentation/offers_screen.dart';
import '../features/promotions/presentation/special_screen.dart';
import '../features/settings/presentation/account_screen.dart';
import '../features/settings/presentation/business_settings_screens.dart';
import '../features/settings/presentation/event_package_screen.dart';
import '../features/settings/presentation/location_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/shell/more_screen.dart';
import '../features/special_delivery/presentation/coverage_screen.dart';
import '../features/special_delivery/presentation/special_deliveries_screens.dart';
import '../features/support/presentation/support_screens.dart';
import '../features/wallet/presentation/wallet_screen.dart';
import '../features/wallet/presentation/withdraw_screen.dart';
import '../features/deliveries/deliveries_screen.dart';
import '../features/bookings/bookings_screen.dart';
import '../features/ops/cooking_screen.dart';
import '../features/ops/floor_screens.dart';
import '../features/ops/packing_screen.dart';
import '../features/ops/invoices_screen.dart';
import '../features/ops/reservations_screen.dart';
import '../features/ops/team_queue_screen.dart';
import '../features/ops/customers_screen.dart';
import '../features/ops/finance_screen.dart';
import '../features/ops/inventory_screen.dart';
import '../features/ops/kitchen_reports_screen.dart';
import '../features/ops/operations_settings_screen.dart';
import '../features/ops/departments_screen.dart';
import '../features/ops/staff_screen.dart';
import '../features/ops/service_screen.dart';
import '../features/ops/tables_screen.dart';
import '../features/ops/take_order_screen.dart';
import '../features/hosts/hosts_screen.dart';
import '../features/inbox/team_inbox.dart';
import '../features/modules/programmes_screen.dart';
import '../features/modules/reports_screen.dart';
import '../features/modules/store_screen.dart';

const _authPaths = {'/login', '/register', '/register/done'};

/// Where a visitor must be sent, given the session and where they are now.
/// Returns null to stay. Pure so it can be tested without a widget tree.
String? appRedirect(SessionStatus status, Uri location) {
  final path = location.path;
  switch (status) {
    case SessionStatus.restoring:
      return path == '/splash' ? null : '/splash';
    case SessionStatus.unreachable:
      return path == '/offline' ? null : '/offline';
    case SessionStatus.blocked:
      return path == '/blocked' ? null : '/blocked';
    case SessionStatus.unauthenticated:
      if (_authPaths.contains(path)) return null;
      // Remember a deep link (a notification, a shared order) to open after sign-in.
      final from = path == '/splash' || path == '/offline' || path == '/blocked' || path == '/dashboard'
          ? null
          : location.toString();
      return from == null ? '/login' : '/login?from=${Uri.encodeComponent(from)}';
    case SessionStatus.authenticated:
      if (path == '/login') {
        final from = location.queryParameters['from'];
        return (from != null && from.startsWith('/')) ? from : '/dashboard';
      }
      if (_authPaths.contains(path) || path == '/splash' || path == '/offline' || path == '/blocked' || path == '/') {
        return '/dashboard';
      }
      return null;
  }
}

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(sessionProvider.select((state) => state.status), (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) => appRedirect(ref.read(sessionProvider).status, state.uri),
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/offline', builder: (_, _) => const ConnectionProblemScreen()),
      GoRoute(path: '/blocked', builder: (_, _) => const BlockedAccountScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, _) => const RegisterScreen()),
      GoRoute(
        path: '/register/done',
        builder: (_, state) => RegistrationDoneScreen(approved: state.uri.queryParameters['approved'] == '1'),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/dashboard', builder: (_, _) => const DashboardScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/orders', builder: (_, _) => const OrdersScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/menu', builder: (_, _) => const MenuScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/wallet', builder: (_, _) => const WalletScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/more', builder: (_, _) => const MoreScreen())]),
        ],
      ),
      GoRoute(
        path: '/orders/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, state) => OrderDetailScreen(orderId: state.pathParameters['id']!),
      ),
      _full('/menu/new', (_, _) => const MenuFormScreen()),
      _full('/menu/:id/edit', (_, state) => MenuFormScreen(itemId: state.pathParameters['id'])),
      _full('/wallet/withdraw', (_, _) => const WithdrawScreen()),
      _full('/notifications', (_, _) => const NotificationsScreen()),
      _full('/messages', (_, _) => const MessagesScreen()),
      _full('/messages/:id', (_, state) => ChatThreadScreen(conversationId: state.pathParameters['id']!)),
      _full('/support', (_, _) => const SupportScreen()),
      _full('/support/new', (_, _) => const NewSupportRequestScreen()),
      _full('/support/:id', (_, state) => SupportTicketScreen(ticketId: state.pathParameters['id']!)),
      _full('/special', (_, _) => const SpecialScreen()),
      _full('/offers', (_, _) => const OffersScreen()),
      _full('/settings', (_, _) => const AccountScreen()),
      _full('/settings/account', (_, _) => const AccountScreen()),
      _full('/settings/location', (_, _) => const LocationScreen()),
      _full('/settings/type', (_, _) => const VendorTypeScreen()),
      _full('/settings/ordering', (_, _) => const OrderingSettingsScreen()),
      _full('/settings/nationwide', (_, _) => const NationwideScreen()),
      _full('/settings/events', (_, _) => const EventPackageScreen()),
      // Big-event delivery: where the kitchen delivers, and requests outside that.
      _full('/settings/coverage', (_, _) => const DeliveryCoverageScreen()),
      _full('/special-deliveries', (_, _) => const SpecialDeliveriesScreen()),
      _full('/attendance', (_, _) => const AttendanceScreen()),
      // The kitchen's own couriers, and the optional modules.
      _full('/deliveries', (_, _) => const DeliveriesScreen()),
      _full('/bookings', (_, _) => const BookingsScreen()),
      // The website's floor and kitchen pages (lib/features/ops/).
      _full('/cooking', (_, _) => const CookingScreen()),
      _full('/floor', (_, _) => const FloorScreen()),
      _full('/my-tables', (_, _) => const MyTablesScreen()),
      _full('/take-order', (_, state) => TakeOrderScreen(tableId: state.uri.queryParameters['table'])),
      _full('/service', (_, _) => const ServiceScreen()),
      _full('/tables', (_, _) => const TablesScreen()),
      _full('/packing', (_, _) => const PackingScreen()),
      _full('/reservations', (_, _) => const ReservationsScreen()),
      _full('/invoices', (_, state) => InvoicesScreen(invoiceId: state.uri.queryParameters['invoice'])),
      _full('/cashier', (_, _) => const CashierScreen()),
      _full('/team-queue', (_, _) => const TeamQueueScreen()),
      _full('/staff', (_, _) => const StaffScreen()),
      _full('/departments', (_, _) => const DepartmentsScreen()),
      _full('/activity', (_, _) => const ActivityScreen()),
      _full('/customers', (_, _) => const CustomersScreen()),
      _full('/inventory', (_, _) => const InventoryScreen()),
      _full('/finance', (_, _) => const FinanceScreen()),
      _full('/kitchen-reports', (_, _) => const KitchenReportsScreen()),
      _full('/operations', (_, _) => const OperationsSettingsScreen()),
      _full('/hosts', (_, _) => const HostsScreen()),
      _full('/add-business', (_, _) => const RegisterScreen(addToAccount: true)),
      _full('/inbox', (_, _) => const TeamInboxScreen()),
      _full('/store', (_, state) => StoreScreen(initialTab: state.uri.queryParameters['tab'])),
      _full('/programmes', (_, state) => ProgrammesScreen(initialTab: state.uri.queryParameters['tab'])),
      _full('/reports/builder', (_, _) => const ReportBuilderScreen()),
      _full('/settings/modules', (_, _) => const ModulesScreen()),
      _full('/special-deliveries/:id', (_, state) => SpecialDeliveryDetailScreen(requestId: state.pathParameters['id']!)),
    ],
  );
});

/// A screen that opens over the tabs, full screen.
GoRoute _full(String path, Widget Function(BuildContext, GoRouterState) builder) =>
    GoRoute(path: path, parentNavigatorKey: rootNavigatorKey, builder: builder);
