import '../../i18n/language_switch.dart';
import '../attendance/attendance_repository.dart';
import '../modules/reports_screen.dart';
import '../workspace/workspace.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/providers.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/feedback.dart';
import '../../core/widgets/neighbour_entry.dart';
import '../../core/widgets/devices_entry.dart';
import '../../preview/preview_mode.dart';
import '../../root/role_switcher.dart';
import '../../root/workspace_picker.dart';
import '../../ui/vendor_types.dart' show serviceOfType;
import '../../core/network/json.dart';
import '../auth/application/session.dart';
import '../chat/application/chat_providers.dart';
import '../notifications/application/notifications_providers.dart';
import '../support/application/support_providers.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  static Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final yes = await confirm(
      context,
      title: 'Sign out?',
      message: 'You will need a new SMS code to sign in again.',
      confirmLabel: 'Sign out',
    );
    if (yes) await ref.read(sessionProvider.notifier).logout();
  }

  /// What this person may open; until it loads, everything shows (as before).
  static KitchenWorkspace _ws(WidgetRef ref) =>
      ref.watch(workspaceProvider).value ?? const KitchenWorkspace();

  /// Who may change the kitchen's details (PATCH /vendor/profile).
  static const _profileEdit = [
    'settings.edit_profile',
    'settings.images',
    'settings.contact',
    'settings.hours',
    'settings.payment_preferences',
  ];

  Future<void> _switchWorkspace(
    BuildContext context,
    WidgetRef ref,
    RoleSwitcher? switcher,
  ) async {
    if (switcher == null) {
      showError(context, 'Workspace switching is unavailable here.');
      return;
    }
    await showWorkspacePicker(
      context,
      loadWorkspaces: () async {
        final result = asJson(
          await ref.read(apiClientProvider).get('/identity/workspaces'),
        );
        return asJsonList(result['workspaces']);
      },
      onSelect: (workspace) async {
        final id = Uri.encodeComponent((workspace['id'] ?? '').toString());
        final response = asJson(
          await ref
              .read(apiClientProvider)
              .post(
                '/identity/workspaces/$id/switch',
                data: <String, dynamic>{},
              ),
        );
        await activateWorkspaceToken(
          switcher: switcher,
          type: (workspace['type'] ?? '').toString(),
          response: response,
        );
      },
    );
  }

  /// The big-event screens this person may open, each with its server route's list.
  static List<Widget> _bigEventTiles(
    WidgetRef ref,
    Widget Function(IconData, String, String, {int badge, String? subtitle})
    tile,
  ) {
    final ws = _ws(ref);
    return [
      if (ws.canAny(const [
        'settings.kitchen_settings',
        'settings.view_profile',
        'events.packages',
        'events.view',
      ]))
        tile(
          Icons.celebration_outlined,
          'Big event packages',
          '/settings/events',
          subtitle: 'Weddings, parties and office events',
        ),
      if (ws.canAny(const ['delivery.settings', 'events.packages']))
        tile(
          Icons.map_outlined,
          'Delivery coverage',
          '/settings/coverage',
          subtitle: 'Where you deliver big-event orders',
        ),
      if (ws.canAny(const ['delivery.fees', 'events.packages']))
        tile(
          Icons.local_shipping_outlined,
          'Special deliveries',
          '/special-deliveries',
          subtitle: 'Requests outside your coverage',
        ),
      if (ws.canAny(const ['delivery.fees', 'delivery.settings']))
        tile(Icons.public_rounded, 'Nationwide events', '/settings/nationwide'),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final preview = ref.watch(previewModeProvider);
    // Null outside the unified app (tests, the preview entry point).
    final switcher = RoleSwitcher.maybeOf(context);
    final vendor = ref.watch(vendorProvider);
    final chats = ref.watch(chatUnreadProvider).value ?? 0;
    final support = ref.watch(supportUnreadProvider).value ?? 0;
    final alerts = ref.watch(notificationsProvider).value?.unreadCount ?? 0;

    Widget tile(
      IconData icon,
      String title,
      String route, {
      int badge = 0,
      String? subtitle,
    }) => ListTile(
      leading: Icon(icon, color: theme.colorScheme.primary),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: badge > 0
          ? CountBadge(count: badge)
          : const Icon(Icons.chevron_right_rounded),
      onTap: () => context.push(route),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('More'),
        // Also at the bottom of the page; here so it is found without scrolling.
        actions: [
          if (!preview)
            TextButton.icon(
              onPressed: () => _signOut(context, ref),
              icon: const Icon(Icons.logout_rounded, size: 20),
              label: const Text('Sign out'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            children: [
              AppCard(
                onTap: () => context.push('/settings/account'),
                child: Row(
                  children: [
                    AppImage(
                      url: vendor.avatarUrl,
                      width: 52,
                      height: 52,
                      radius: 16,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            vendor.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                          Text(vendor.phone, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ],
                ),
              ),
              if (!preview)
                AppCard(
                  onTap: () => _switchWorkspace(context, ref, switcher),
                  child: Row(
                    children: [
                      Icon(
                        Icons.swap_horiz_rounded,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'My workspaces',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Switch between linked KitchenLink accounts',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                ),
              // Deliveries by our own couriers, and the modules this kitchen turned on.
              Builder(
                builder: (context) {
                  final ws = ref.watch(workspaceProvider).value;
                  final on =
                      ref.watch(kitchenModulesOnProvider).value ??
                      const <String>{};
                  if (ws == null) return const SizedBox.shrink();
                  final rows = <Widget>[
                    // The website's floor and kitchen pages, for whoever may open them.
                    tile(Icons.assignment_turned_in_outlined, 'Team queue', '/team-queue', subtitle: 'Tickets to accept, collect and serve'),
                    if (ws.canAny(const ['kitchen.view_queue']))
                      tile(Icons.soup_kitchen_outlined, 'Cooking', '/cooking', badge: ws.count('queue'), subtitle: 'Tickets for your department'),
                    if (ws.canAny(const ['tables.seat', 'tables.waitlist', 'tables.sessions_view', 'reservations.check_in']))
                      tile(Icons.grid_view_outlined, 'Floor', '/floor', badge: ws.count('waiting_list'), subtitle: 'Tables, waiting list and arrivals'),
                    if (ws.canAny(const ['service.view_assigned', 'service.order_for_guests']))
                      tile(Icons.room_service_outlined, 'My tables', '/my-tables', badge: ws.count('my_tables'), subtitle: 'Your guests, ready items and bills'),
                    if (ws.canAny(const ['service.order_for_guests']))
                      tile(Icons.edit_note_outlined, 'Take order', '/take-order', subtitle: 'Order for a guest at their seat'),
                    if (ws.canAny(const ['service.view_ready', 'service.takeaway', 'service.dine_in', 'delivery.view_orders', 'service.view_assigned', 'service.customer_requests']))
                      tile(Icons.notifications_active_outlined, 'Service & pickup', '/service', badge: ws.count('ready_orders'), subtitle: 'Collect and serve what is ready'),
                    if (ws.canAny(const ['tables.view']))
                      tile(Icons.qr_code_2, 'Tables & QR', '/tables', subtitle: 'Tables, seats and their QR codes'),
                    if (ws.canAny(const ['packing.view']))
                      tile(Icons.inventory_2_outlined, 'Packing', '/packing', badge: ws.count('to_pack'), subtitle: 'Takeaway, leftovers and deliveries'),
                    if (ws.canAny(const ['reservations.view', 'reservations.active_sessions', 'reservations.table_availability']))
                      tile(Icons.event_note_outlined, 'Reservations', '/reservations', badge: ws.count('bookings_to_confirm'), subtitle: 'Table bookings, free tables, dining now'),
                    if (ws.canAny(const ['invoices.view', 'invoices.outstanding']))
                      tile(Icons.receipt_long_outlined, 'Invoices & payments', '/invoices', badge: ws.count('open_invoices'), subtitle: 'Bills, payments and refunds'),
                    if (ws.canAny(const ['invoices.cashier_sessions', 'invoices.cashier_reports', 'invoices.process_payment', 'invoices.cash']))
                      tile(Icons.point_of_sale_outlined, 'Cashier till', '/cashier', subtitle: 'Open and close your till'),
                    if (ws.canAny(const ['finance.expenses_view', 'finance.profit_loss', 'finance.transactions']))
                      tile(Icons.account_balance_outlined, 'Finance', '/finance', subtitle: 'Expenses, profit and money in & out'),
                    if (ws.canAny(const ['reports.sales', 'reports.orders', 'reports.products', 'reports.departments', 'reports.employees', 'reports.inventory', 'reports.financial', 'reports.payments', 'reports.customers', 'finance.revenue', 'overview.department_performance', 'overview.financial_summary']))
                      tile(Icons.bar_chart_outlined, 'Reports', '/kitchen-reports', subtitle: 'Day, week, month and year'),
                    if (ws.canAny(const ['inventory.view', 'inventory.view_alerts', 'inventory.purchase_orders', 'inventory.receive_deliveries']))
                      serviceOfType(vendor.vendorType) == 'grocery'
                          ? tile(Icons.local_shipping_outlined, 'Suppliers & purchases', '/inventory', subtitle: 'Purchase orders and suppliers')
                          : tile(Icons.warehouse_outlined, 'Inventory', '/inventory', subtitle: 'Stock, purchase orders and suppliers'),
                    if (ws.canAny(const ['customers.view', 'customers.feedback', 'customers.reviews']))
                      tile(Icons.handshake_outlined, 'Customers', '/customers', subtitle: 'Regulars, loyalty points and feedback'),
                    if (ws.canAny(const ['staff.view', 'roles.view', 'staff.schedules', 'staff.attendance']))
                      tile(Icons.badge_outlined, 'Staff & roles', '/staff', subtitle: 'Employees, roles and schedules'),
                    if (ws.canAny(const ['departments.view']))
                      tile(Icons.layers_outlined, 'Departments', '/departments', subtitle: 'Kitchen, coffee, bakery… each with its queue'),
                    if (ws.canAny(const ['reservations.deposits', 'settings.operational_rules', 'settings.payment_preferences', 'settings.notifications', 'notifications.order_alerts', 'notifications.employee_alerts', 'finance.settings', 'customers.loyalty']))
                      tile(Icons.tune, 'Operations settings', '/operations', subtitle: 'When guests pay, alerts, loyalty, bookings'),
                    if (ws.canAny(const ['audit.kitchen_logs', 'audit.employee_logs', 'audit.financial_logs', 'audit.permission_changes', 'audit.login_history', 'audit.security_events', 'overview.activity_logs', 'staff.view_activity', 'roles.history']))
                      tile(Icons.history, 'Activity log', '/activity', subtitle: 'Who did what, newest first'),
                    if (ws.seesBookings)
                      tile(
                        Icons.event_available_outlined,
                        'Bookings',
                        '/bookings',
                        subtitle: 'Tables in use, booked tables and big events',
                      ),
                    if (ws.seesDeliveries)
                      tile(
                        Icons.delivery_dining_outlined,
                        ws.coordinatesDeliveries
                            ? 'Deliveries'
                            : 'My deliveries',
                        '/deliveries',
                        badge: ws.deliveriesBadge,
                        subtitle: 'Your own couriers and KitchenLink workers',
                      ),
                    if (on.contains('store') && ws.seesStore)
                      serviceOfType(vendor.vendorType) == 'grocery'
                          ? tile(
                              Icons.shopping_basket_outlined,
                              'Shop',
                              '/store',
                              badge: ws.storeBadge,
                              subtitle:
                                  'Your products, their stock and your orders',
                            )
                          : tile(
                              Icons.shopping_bag_outlined,
                              'Store',
                              '/store',
                              badge: ws.storeBadge,
                              subtitle: 'Products you sell next to your food',
                            ),
                    if (on.contains('programmes') && ws.seesProgrammes)
                      tile(
                        Icons.school_outlined,
                        'Programmes',
                        '/programmes',
                        badge: ws.programmesBadge,
                        subtitle: 'Training, classes and applications',
                      ),
                    if (on.contains('advanced_reports') && ws.seesReports)
                      tile(
                        Icons.bar_chart_rounded,
                        'Report builder',
                        '/reports/builder',
                        subtitle: 'See a report, then download it',
                      ),
                  ];
                  if (rows.isEmpty) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionHeader('Work'),
                      AppCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (var i = 0; i < rows.length; i++) ...[
                              if (i > 0) const Divider(),
                              rows[i],
                            ],
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SectionHeader('Customers'),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    tile(
                      Icons.chat_bubble_outline_rounded,
                      'Messages',
                      '/messages',
                      badge: chats,
                    ),
                    const Divider(),
                    const NeighbourTile(kitchen: true),
                    const Divider(),
                    tile(
                      Icons.notifications_none_rounded,
                      'Notifications',
                      '/notifications',
                      badge: alerts,
                    ),
                    const Divider(),
                    tile(
                      Icons.inbox_outlined,
                      'Team inbox',
                      '/inbox',
                      badge:
                          ref.watch(workspaceProvider).value?.count('inbox') ??
                          0,
                      subtitle: 'Alerts for your role and team messages',
                    ),
                  ],
                ),
              ),
              SectionHeader(
                serviceOfType(vendor.vendorType) == 'grocery'
                    ? 'Promote your shop'
                    : 'Promote your kitchen',
              ),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    tile(
                      Icons.wb_twilight_rounded,
                      "Tomorrow's special",
                      '/special',
                    ),
                    const Divider(),
                    tile(Icons.local_offer_outlined, 'Offer days', '/offers'),
                  ],
                ),
              ),
              // Today's team and clocking people in or out, for whoever manages attendance.
              if (ref.watch(kitchenMeProvider).value?.managesAttendance ??
                  false) ...[
                const SectionHeader('Team'),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: tile(
                    Icons.schedule_rounded,
                    'Attendance',
                    '/attendance',
                    subtitle: 'Who is in today, clock in and out',
                  ),
                ),
              ],
              // Each tile only for people the server lets open it (the same lists as its routes).
              const SectionHeader('Settings'),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    tile(
                      Icons.storefront_outlined,
                      'Account details',
                      '/settings/account',
                    ),
                    if (ref.watch(workspaceProvider).value?.isAdmin ??
                        false) ...[
                      const Divider(),
                      tile(
                        Icons.extension_outlined,
                        'Modules',
                        '/settings/modules',
                        subtitle: 'Big events, store, programmes, reports',
                      ),
                      const Divider(),
                      tile(
                        Icons.handshake_outlined,
                        'Hosts & partnerships',
                        '/hosts',
                        subtitle: 'Hosts who bring you customers and events',
                      ),
                      const Divider(),
                      tile(
                        Icons.add_business_outlined,
                        'Add a restaurant or shop',
                        '/add-business',
                        subtitle: 'Another business on the same phone number',
                      ),
                    ],
                    if (_ws(ref).canAny(_profileEdit)) ...[
                      const Divider(),
                      tile(
                        Icons.location_on_outlined,
                        serviceOfType(vendor.vendorType) == 'grocery'
                            ? 'Shop location'
                            : 'Kitchen location',
                        '/settings/location',
                        subtitle: vendor.location.summary,
                      ),
                    ],
                    if (_ws(ref).can('settings.kitchen_settings')) ...[
                      const Divider(),
                      tile(
                        Icons.category_outlined,
                        serviceOfType(vendor.vendorType) == 'grocery'
                            ? 'Shop type'
                            : 'Kitchen type',
                        '/settings/type',
                        subtitle: vendor.vendorTypeLabel,
                      ),
                    ],
                    if (_ws(ref).canAny(const [
                      'settings.view_profile',
                      'settings.order_acceptance',
                    ])) ...[
                      const Divider(),
                      tile(
                        Icons.rule_rounded,
                        'How you take orders',
                        '/settings/ordering',
                      ),
                    ],
                  ],
                ),
              ),
              // Big events (module): packages, where the kitchen delivers events and special requests.
              // Shown unless the server says the module is off (a failed load keeps it).
              if ((!ref.watch(kitchenModulesOnProvider).hasValue ||
                      ref
                          .watch(kitchenModulesOnProvider)
                          .requireValue
                          .contains('big_events')) &&
                  _bigEventTiles(ref, tile).isNotEmpty) ...[
                const SectionHeader('Big events'),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final (i, row) in _bigEventTiles(
                        ref,
                        tile,
                      ).indexed) ...[if (i > 0) const Divider(), row],
                    ],
                  ),
                ),
              ],
              const SectionHeader('Language'),
              const AppCard(padding: EdgeInsets.zero, child: LanguageTile()),
              const SectionHeader('Help'),
              AppCard(
                padding: EdgeInsets.zero,
                child: tile(
                  Icons.support_agent_rounded,
                  'Help & support',
                  '/support',
                  badge: support,
                ),
              ),
              if (switcher != null) ...[
                const SectionHeader('KitchenLink'),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: Icon(
                      Icons.storefront_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text(
                      'Back to the marketplace',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text('Stay signed in as this kitchen'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: switcher.visitMarketplace,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              if (preview)
                const AppCard(
                  child: Row(
                    children: [
                      Icon(Icons.visibility_outlined),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Preview mode. You are not signed in: every screen shows sample data and changes are not saved. '
                          'Run the app with `flutter run` and choose Vendor to sign in for real.',
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                OutlinedButton.icon(
                  onPressed: () => openRoleDevices(context, ref, prefix: '/vendor', onSignedOutHere: () => ref.read(sessionProvider.notifier).logout()),
                  icon: const Icon(Icons.phonelink_lock_outlined),
                  label: const Text('Signed-in devices'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _signOut(context, ref),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Sign out'),
                ),
                TextButton(
                  onPressed: () async {
                    final yes = await confirm(
                      context,
                      title: 'Sign out of all devices?',
                      message:
                          'Every phone signed in to this kitchen will be signed out, including this one.',
                      confirmLabel: 'Sign out everywhere',
                      destructive: true,
                    );
                    if (yes)
                      await ref
                          .read(sessionProvider.notifier)
                          .logout(everywhere: true);
                  },
                  child: const Text('Sign out of all devices'),
                ),
              ],
              const SizedBox(height: 8),
              Center(
                child: Text(
                  preview
                      ? 'KitchenLink Kitchen · preview (no server)'
                      : 'KitchenLink Kitchen · ${AppConfig.current.apiBaseUrl}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
