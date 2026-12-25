import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app.dart';
import '../client/market_app.dart';
import '../client/table_link.dart';
import '../driver/app/driver_app.dart';
import '../screens/admin_app.dart';
import '../i18n/language.dart';
import 'role_switcher.dart';

/// The one KitchenLink app. It shows the marketplace, or the screens of the
/// role the person signed in as (kitchen, delivery worker, admin). Each role
/// keeps its own sign-in and token, exactly as on the website, and switching
/// role rebuilds that role's screens from scratch.
class KitchenLinkRoot extends StatefulWidget {
  const KitchenLinkRoot({super.key, this.store = const RoleStore(), this.links});

  final RoleStore store;

  /// Links opened from outside the app (`main.dart` passes the phone's).
  /// A table's `/menu/<token>` link opens its menu in the marketplace.
  final Stream<Uri>? links;

  @override
  State<KitchenLinkRoot> createState() => _KitchenLinkRootState();
}

class _KitchenLinkRootState extends State<KitchenLinkRoot> {
  AppRole? _role;
  int _appInstance = 0;

  /// The signed-in role visiting the marketplace, if any.
  AppRole? _returnTo;

  StreamSubscription<Uri>? _links;

  @override
  void initState() {
    super.initState();
    widget.store.read().then((role) {
      if (!mounted) return;
      setState(() => _role = role);
      if (TableLinks.pending.value != null || TableLinks.pendingRide.value != null) _visitMarketplace();
    });
    _links = widget.links?.listen((uri) async {
      if (await TableLinks.open(uri) && mounted) _visitMarketplace();
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _links?.cancel();
    super.dispose();
  }

  void _open(AppRole role) {
    setState(() {
      _role = role;
      _returnTo = null;
      _appInstance++;
    });
    widget.store.write(role);
  }

  /// A visit, not a switch: the saved role is left alone, so reopening the
  /// app goes straight back to the kitchen or delivery screens, and the
  /// role's token stays on the phone.
  void _visitMarketplace() {
    final from = _role;
    if (from == null || from == AppRole.marketplace) return;
    setState(() {
      _role = AppRole.marketplace;
      _returnTo = from;
    });
  }

  Widget _app(AppRole role) {
    switch (role) {
      case AppRole.marketplace:
        return buildMarketApp();
      case AppRole.vendor:
        // A failed load shows "Try again", never retried silently.
        return ProviderScope(retry: (_, _) => null, child: const KitchenLinkApp());
      case AppRole.driver:
        return ProviderScope(retry: (_, _) => null, overrides: driverOverrides, child: const KitchenLinkDeliveryApp());
      case AppRole.admin:
        return buildAdminApp();
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = _role;
    if (role == null) {
      // Reading the remembered role takes a moment at launch.
      return const ColoredBox(color: Color(0xFFFAF7F4));
    }
    return RoleSwitcher(
      current: role,
      open: _open,
      returnTo: _returnTo,
      onVisitMarketplace: _visitMarketplace,
      child: LanguageScope(child: KeyedSubtree(key: ValueKey('$role-$_appInstance'), child: _app(role))),
    );
  }
}
