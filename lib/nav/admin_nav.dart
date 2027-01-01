import 'package:flutter/material.dart';

/// One page of the admin app. Each needs one permission; a team member only
/// sees, and can only open, the pages their role allows. `owner` pages are
/// for the owner (super admin) only. Same table as the website's adminNav.js.
class AdminPage {
  const AdminPage(this.id, this.label, this.icon, {this.permission, this.owner = false});

  final String id;
  final String label;
  final IconData icon;
  final String? permission;
  final bool owner;

  bool allowed({required bool Function(String) can, required bool isOwner}) =>
      (!owner || isOwner) && (permission == null || can(permission!));
}

class AdminSection {
  const AdminSection(this.id, this.label, this.pages);

  final String id;
  final String label;
  final List<AdminPage> pages;
}

class Pages {
  static const overview = AdminPage('overview', 'Overview', Icons.dashboard_outlined, permission: 'dashboard:read');
  static const orders = AdminPage('orders', 'Orders', Icons.assignment_outlined, permission: 'orders:read');
  static const deliveries = AdminPage('deliveries', 'Deliveries', Icons.delivery_dining_outlined, permission: 'deliveries:read');
  static const vendors = AdminPage('vendors', 'Vendors', Icons.storefront_outlined, permission: 'vendors:read');
  static const drivers = AdminPage('drivers', 'Delivery Workers', Icons.pedal_bike_outlined, permission: 'drivers:read');
  static const users = AdminPage('users', 'Customers', Icons.people_outline, permission: 'users:read');
  static const categories = AdminPage('categories', 'Categories', Icons.sell_outlined, permission: 'categories:read');
  static const marketCatalog = AdminPage('marketplace', 'Marketplace catalogue', Icons.account_tree_outlined, permission: 'categories:read');
  static const modules = AdminPage('modules', 'Kitchen modules', Icons.extension_outlined, permission: 'vendors:read');
  static const bigEvents = AdminPage('big-events', 'Big events', Icons.celebration_outlined, permission: 'deliveries:read');
  static const partnerships = AdminPage('partnerships', 'Hosts & events', Icons.handshake_outlined, permission: 'hosts:read');
  static const groceryProducts = AdminPage('grocery-products', 'Grocery products', Icons.shopping_basket_outlined, permission: 'vendors:read');
  static const taxi = AdminPage('taxi', 'Taxi', Icons.local_taxi_outlined, permission: 'drivers:read');
  static const nearbyServices = AdminPage('nearby-services', 'Nearby services', Icons.content_cut_rounded, permission: 'neighbour:read');
  static const complaints = AdminPage('complaints', 'Support & Complaints', Icons.report_outlined, permission: 'complaints:read');
  static const chats = AdminPage('chats', 'Customer–Kitchen Chats', Icons.forum_outlined, permission: 'chats:read');
  static const neighbourReports = AdminPage('neighbour-reports', 'My Neighbour reports', Icons.flag_outlined, permission: 'neighbour:read');
  static const payments = AdminPage('payments', 'Payments', Icons.credit_card_outlined, permission: 'payments:read');
  static const payouts = AdminPage('payouts', 'Payouts', Icons.account_balance_wallet_outlined, permission: 'payouts:read');
  static const refunds = AdminPage('refunds', 'Refunds', Icons.replay_outlined, permission: 'refunds:read');
  static const serviceBookings = AdminPage('service-bookings', 'Service bookings', Icons.event_available_outlined, permission: 'neighbour:read');
  static const servicePayouts = AdminPage('service-payouts', 'Service payouts', Icons.payments_outlined, permission: 'payouts:read');
  static const books = AdminPage('books', 'Platform Books', Icons.menu_book_outlined, permission: 'wallet:read');
  static const analytics = AdminPage('analytics', 'Analytics', Icons.bar_chart_outlined, permission: 'analytics:read');
  static const team = AdminPage('team', 'Team', Icons.groups_outlined, permission: 'team:manage', owner: true);
  static const platform = AdminPage('platform', "Owner's Money", Icons.account_balance_outlined, owner: true);
  static const audit = AdminPage('audit', 'Audit Log', Icons.receipt_long_outlined, permission: 'actions:read', owner: true);
  static const heroAdverts = AdminPage('hero-adverts', 'Hero adverts', Icons.campaign_outlined, owner: true);

  // Settings: each option is its own page.
  static const settingsProfile = AdminPage('settings/profile', 'Profile', Icons.person_outline);
  static const settingsRules = AdminPage('settings/rules', 'Delivery & pickup rules', Icons.radar_outlined, permission: 'dashboard:read');
  static const settingsBanks = AdminPage('settings/bank-accounts', 'Bank account numbers', Icons.account_balance_outlined, permission: 'payouts:read');
  static const settingsFees = AdminPage('settings/delivery-fees', 'Delivery fee by distance', Icons.route_outlined, permission: 'deliveries:read');
  static const settingsTiming = AdminPage('settings/delivery-timing', 'Delivery timing', Icons.timer_outlined, permission: 'deliveries:read');

  static const settingsApprovals = AdminPage('settings/approvals', 'Admin approval', Icons.verified_user_outlined);
  static const settings = [settingsProfile, settingsRules, settingsBanks, settingsFees, settingsTiming, settingsApprovals];

  static const sections = [
    AdminSection('overview', 'Overview', [overview]),
    AdminSection('operations', 'Operations', [orders, deliveries, bigEvents, vendors, groceryProducts, drivers, taxi, nearbyServices, users, categories, marketCatalog, modules]),
    AdminSection('support', 'Support', [complaints, chats, neighbourReports]),
    // Named and grouped like the website's sidebar: Analytics sits under Money.
    AdminSection('finance', 'Money', [payments, payouts, refunds, serviceBookings, servicePayouts, books, analytics]),
    AdminSection('partnerships', 'Partnerships', [partnerships]),
    AdminSection('owner', 'Owner', [team, platform, heroAdverts, audit]),
    AdminSection('account', 'Account', settings),
  ];

  static AdminPage? byId(String id) {
    for (final section in sections) {
      for (final page in section.pages) {
        if (page.id == id) return page;
      }
    }
    return null;
  }
}

/// A page plus deep-link parameters (e.g. `order` to open that order).
class AdminRoute {
  const AdminRoute(this.page, [this.params = const {}]);

  final AdminPage page;
  final Map<String, String> params;

  /// Parses a website link such as `/admin-dashboard/orders?order=123`, as
  /// carried by notifications, into the matching page.
  static const _grouped = {
    'deliveries/big-events': 'big-events',
    'delivery-management': 'big-events',
    'people/kitchens': 'vendors',
    'people/grocery-products': 'grocery-products',
    'people/taxi-drivers': 'taxi',
    'people/delivery-workers': 'drivers',
    'people/customers': 'users',
    'kitchen-setup': 'categories',
    'kitchen-setup/categories': 'categories',
    'kitchen-setup/modules': 'modules',
    'support': 'complaints',
    'support/requests': 'complaints',
    'support/chats': 'chats',
    'support/neighbour': 'neighbour-reports',
    'money': 'payments',
    'money/payments': 'payments',
    'money/refunds': 'refunds',
    'money/payouts': 'payouts',
    'money/books': 'books',
    'money/service-bookings': 'service-bookings',
    'money/service-payouts': 'service-payouts',
    'settings/delivery': 'settings/rules',
  };

  static AdminRoute fromLink(String? link) {
    if (link == null || link.isEmpty) return const AdminRoute(Pages.overview);
    final uri = Uri.tryParse(link);
    if (uri == null) return const AdminRoute(Pages.overview);
    var path = uri.path.replaceAll(RegExp(r'/+$'), '');
    path = path.replaceFirst(RegExp(r'^/admin-dashboard/?'), '');
    if (path.isEmpty) return AdminRoute(Pages.overview, uri.queryParameters);
    if (path == 'settings') path = Pages.settingsProfile.id;
    // The website's grouped pages (`/people/kitchens`, `/money/payments`…).
    // Taxi tabs (`/taxi/bookings`…) open that tab; the drivers tab sits in People too.
    if (path.startsWith('taxi/') || path == 'people/taxi-drivers') {
      final tab = path == 'people/taxi-drivers' ? 'drivers' : path.substring(5);
      return AdminRoute(Pages.taxi, {...uri.queryParameters, 'tab': tab});
    }
    // Marketplace catalogue tabs (`/marketplace/requests`…) open that tab.
    if (path.startsWith('marketplace/')) return AdminRoute(Pages.marketCatalog, {...uri.queryParameters, 'tab': path.substring(12)});
    // Nearby services tabs (`/nearby-services/custom`…) open that tab.
    if (path.startsWith('nearby-services/')) return AdminRoute(Pages.nearbyServices, {...uri.queryParameters, 'tab': path.substring(16)});
    path = _grouped[path] ?? (path.startsWith('deliveries/') ? 'deliveries' : path);
    return AdminRoute(Pages.byId(path) ?? Pages.overview, uri.queryParameters);
  }
}
