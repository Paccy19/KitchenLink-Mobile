import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/json.dart';
import '../../core/polled_notifier.dart';
import '../../core/providers.dart';

/// What the signed-in person may do in the kitchen and what is waiting for
/// them (`GET /vendor/workspace`, the website's `useVendor().workspace`).
class KitchenWorkspace {
  const KitchenWorkspace({this.isAdmin = true, this.permissions = const {}, this.counts = const {}, this.grants = const {}, this.departments = const [], this.raw = const {}});

  factory KitchenWorkspace.fromJson(Json json) => KitchenWorkspace(
        isAdmin: boolOf(json['is_admin'], true),
        permissions: asJson(json['permissions']).keys.toSet(),
        counts: {for (final e in asJson(json['counts']).entries) e.key: intOf(e.value)},
        grants: asJson(json['permissions']),
        departments: asJsonList(json['departments']),
        raw: json,
      );

  final bool isAdmin;
  final Set<String> permissions;
  final Map<String, int> counts;

  /// Each permission's scope: 'all' or the department ids it holds for.
  final Json grants;

  /// The kitchen's departments (`{id, name, ...}`).
  final List<Json> departments;

  /// The whole `/vendor/workspace` answer.
  final Json raw;

  /// The website's `canDo(workspace, permission, departmentId)`.
  bool canIn(String permission, [String? departmentId]) {
    if (isAdmin) return true;
    final grant = grants[permission];
    if (grant == null || grant == false) return false;
    if (grant == 'all' || grant == true) return true;
    if (departmentId == null) return true;
    return grant is List && grant.contains(departmentId);
  }

  /// Departments whose [permission] this person holds (all for admins).
  List<Json> departmentsFor(String permission) => [
        for (final d in departments)
          if (isAdmin || grants[permission] == 'all' || (grants[permission] is List && (grants[permission] as List).contains(d['id']))) d,
      ];

  bool can(String permission) => isAdmin || permissions.contains(permission);
  bool canAny(Iterable<String> list) => isAdmin || list.any(permissions.contains);
  int count(String key) => counts[key] ?? 0;

  /// Deliveries: coordinators see every delivery order, couriers their own.
  static const deliveryCoordinator = ['delivery.view_orders', 'delivery.assign_workers', 'delivery.create_assignments', 'delivery.change_assignments', 'delivery.track'];
  bool get seesDeliveries => canAny([...deliveryCoordinator, 'delivery.drive']);
  bool get coordinatesDeliveries => canAny(deliveryCoordinator);
  bool get assignsCouriers => canAny(['delivery.assign_workers', 'delivery.create_assignments', 'delivery.change_assignments']);
  bool get seesStore => canAny(['products.view', 'stock.view', 'picking.view_tasks']);
  bool get seesProgrammes => isAdmin || permissions.any((p) => p.startsWith('programmes.'));
  bool get seesBookings => canAny(['reservations.view', 'tables.sessions_view', 'reservations.active_sessions', 'tables.seat', 'events.view', 'events.orders']);
  /// The report builder (`GET /vendor/reports/preview`): the same list the
  /// server and the website's "Make a report" accept.
  bool get seesReports => canAny(const [
        'reports.sales', 'reports.orders', 'reports.financial', 'finance.revenue', 'finance.transactions',
        'reports.payments', 'invoices.cashier_reports', 'reports.inventory', 'inventory.reports',
        'reports.employees', 'staff.view_performance', 'reservations.view', 'programmes.view', 'products.view',
        'reports.products', 'reports.customers', 'customers.view', 'orders.history',
      ]);

  /// Badges, as on the website's menu.
  int get deliveriesBadge => count('my_deliveries') + count('deliveries_to_take');
  int get storeBadge => count('store_to_pack');
  int get programmesBadge => count('applications_to_review');
}

class WorkspaceNotifier extends PolledNotifier<KitchenWorkspace> {
  @override
  Duration? get pollInterval => const Duration(seconds: 10);

  @override
  Future<KitchenWorkspace> fetch() async =>
      KitchenWorkspace.fromJson(asJson(await ref.read(apiClientProvider).get('/vendor/workspace')));
}

final workspaceProvider = AsyncNotifierProvider.autoDispose<WorkspaceNotifier, KitchenWorkspace>(WorkspaceNotifier.new);

/// New work besides orders: a delivery waiting for one of our couriers, a new
/// store order to confirm, an application to review. The website rings for
/// each; so does the app.
class WorkAlert {
  const WorkAlert(this.text, this.route);
  final String text;
  final String route;
}

class WorkAlertWatcher extends Notifier<WorkAlert?> {
  Map<String, int>? _last;

  @override
  WorkAlert? build() {
    ref.listen(workspaceProvider, (_, next) {
      final ws = next.value;
      if (ws == null) return;
      final before = _last;
      _last = Map.of(ws.counts);
      if (before == null) return; // the first load is only the baseline
      String plural(int n, String one, String many) => '$n ${n == 1 ? one : many}';
      final deliveries = ws.count('deliveries_to_take');
      final store = ws.count('new_store_orders');
      final applications = ws.count('applications_to_review');
      if (deliveries > (before['deliveries_to_take'] ?? 0)) {
        state = WorkAlert('${plural(deliveries, 'delivery', 'deliveries')} waiting for a courier', '/deliveries');
      } else if (store > (before['new_store_orders'] ?? 0)) {
        state = WorkAlert('${plural(store, 'store order', 'store orders')} to confirm', '/store');
      } else if (applications > (before['applications_to_review'] ?? 0)) {
        state = WorkAlert('${plural(applications, 'application', 'applications')} to review', '/programmes');
      }
    }, fireImmediately: true);
    return null;
  }
}

final workAlertProvider = NotifierProvider.autoDispose<WorkAlertWatcher, WorkAlert?>(WorkAlertWatcher.new);
