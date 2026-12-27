import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:provider/provider.dart';
import '../../api/api_client.dart' show Json;
import '../../core/storage/token_store.dart';
import '../../root/role_switcher.dart';
import '../client_theme.dart';
import '../customer_api.dart';
import '../customer_session.dart';
import '../market_models.dart';
import '../market_nav.dart';
import '../taxi_api.dart';
import '../widgets/market_ui.dart';

/// Opens one of the person's accounts (`POST /identity/switch`): a customer or
/// host one in the marketplace, a business or delivery one in its own role.
/// Throws when it can't, for the caller to show.
Future<void> switchToWorkspace(BuildContext context, Json workspace) async {
  final id = (workspace['id'] ?? '').toString();
  final type = (workspace['type'] ?? '').toString();
  final result = await context.read<CustomerApi>().switchWorkspace(id);
  final token = (result['token'] ?? '').toString();
  if (token.isEmpty) {
    throw StateError('The workspace switch did not return a session token.');
  }
  if (!context.mounted) return;
  switch (type) {
    case 'customer':
      await context.read<CustomerSession>().activateWorkspaceSession(result);
      if (context.mounted) Navigator.of(context).popUntil((route) => route.isFirst);
      break;
    case 'host':
      await context.read<CustomerSession>().activateWorkspaceSession(result);
      if (context.mounted) await MarketNav.hostDashboard(context, replaceStack: true);
      break;
    case 'vendor':
      await SecureTokenStore(null, SecureTokenStore.vendorKey).write(token);
      if (context.mounted) {
        final switcher = RoleSwitcher.maybeOf(context);
        if (switcher == null) throw StateError('The app role switcher is unavailable.');
        switcher.open(AppRole.vendor);
      }
      break;
    case 'driver':
      await SecureTokenStore(null, SecureTokenStore.driverKey).write(token);
      if (context.mounted) {
        final switcher = RoleSwitcher.maybeOf(context);
        if (switcher == null) throw StateError('The app role switcher is unavailable.');
        switcher.open(AppRole.driver);
      }
      break;
    default:
      throw StateError('Unsupported workspace type: $type');
  }
}

/// "Switch account" from anywhere in the marketplace (the account menu, the
/// profile's header, My Neighbour): loads the accounts on this number, then
/// shows the same chooser as My accounts.
Future<void> openSwitchAccount(BuildContext context) async {
  List<Json> workspaces;
  try {
    final result = await context.read<CustomerApi>().workspaces();
    final items = result['workspaces'];
    workspaces = items is List ? items.whereType<Map>().map((item) => item.cast<String, dynamic>()).toList() : <Json>[];
  } catch (error) {
    if (context.mounted) showMarketSnack(context, error.toString());
    return;
  }
  if (!context.mounted) return;
  await showAccountTypeChooser(
    context,
    workspaces: workspaces,
    openWorkspace: (workspace) async {
      if (workspace['membership_status'] == 'invited') {
        showMarketSnack(context, 'Accept this workspace invitation before switching to it.');
        return;
      }
      if ((workspace['id'] ?? '').toString().isEmpty) {
        showMarketSnack(context, 'This workspace has no valid membership ID.');
        return;
      }
      try {
        await switchToWorkspace(context, workspace);
      } catch (error) {
        if (context.mounted) showMarketSnack(context, error.toString());
      }
    },
  );
}

/// "Switch account" in My account (the website's AccountTypeChooser): every
/// kind of KitchenLink account. One the person has opens (no new code); one
/// they don't have opens its sign-up with their number filled in.
Future<void> showAccountTypeChooser(
  BuildContext context, {
  required List<Json> workspaces,
  required Future<void> Function(Json workspace) openWorkspace,
}) {
  final phone = localPhone(context.read<CustomerSession>().phone);
  final switcher = RoleSwitcher.maybeOf(context);
  final taxi = context.read<TaxiApi>();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: K.surface,
    builder: (sheetContext) {
      Json? first(String type) => workspaces.where((w) => w['type'] == type && w['membership_status'] != 'invited').firstOrNull;
      final customer = first('customer');
      final businesses = workspaces.where((w) => w['type'] == 'vendor' && w['membership_status'] != 'invited').toList();
      final driver = first('driver');
      final host = workspaces.where((w) => w['type'] == 'host').firstOrNull;

      Future<void> open(Json workspace) async {
        Navigator.of(sheetContext).pop();
        await openWorkspace(workspace);
      }

      void signUp(AppRole role) {
        Navigator.of(sheetContext).pop();
        JoinIntent.signUp(role, phone: phone);
        switcher?.open(role);
      }

      Widget tile(IconData icon, String title, String note, String action, VoidCallback onTap) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: K.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: K.stone200)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Icon(icon, color: K.brown700),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: kText(14, weight: FontWeight.w800)),
                        if (note.isNotEmpty) Text(note, style: kText(11.5, color: K.stone500)),
                      ]),
                    ),
                    Text(action, style: kText(12, weight: FontWeight.w800, color: K.brown700)),
                    const Icon(Icons.chevron_right_rounded),
                  ]),
                ),
              ),
            ),
          );

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Switch account', style: kText(20, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(
              "Choose an account. One you have opens; one you don't have lets you sign up with your number.",
              style: kText(12, color: K.stone500),
            ),
            const SizedBox(height: 12),
            if (customer != null)
              tile(Icons.person_rounded, 'Customer', 'Order food, groceries and rides', customer['current'] == true ? 'In use now' : 'Open account', () => open(customer)),
            for (final business in businesses)
              tile(Icons.storefront_rounded, (business['name'] ?? 'Business').toString(), (business['label'] ?? '').toString(), 'Open account', () => open(business)),
            // Adding a second business is done from the business side (website: Add a restaurant or shop).
            if (businesses.isEmpty)
              tile(Icons.storefront_rounded, 'Restaurant or shop', 'Sell your food, groceries or products', 'Sign up', () => signUp(AppRole.vendor)),
            if (driver != null)
              tile(Icons.delivery_dining_rounded, 'Delivery worker', (driver['name'] ?? '').toString(), 'Open account', () => open(driver))
            else
              tile(Icons.delivery_dining_rounded, 'Delivery worker', 'Deliver orders and get paid for each trip', 'Sign up', () => signUp(AppRole.driver)),
            // A taxi driver is part of this same account.
            FutureBuilder<Json>(
              future: taxi.driver(),
              builder: (context, snapshot) {
                final isDriver = snapshot.data?['driver'] is Map;
                return tile(
                  Icons.local_taxi_rounded,
                  'Taxi driver',
                  isDriver ? 'Your rides and journeys' : 'Drive people or help them move',
                  isDriver ? 'Open account' : 'Sign up',
                  () {
                    Navigator.of(sheetContext).pop();
                    MarketNav.taxiDrive(context);
                  },
                );
              },
            ),
            if (host != null && host['status'] == 'approved')
              tile(Icons.work_rounded, 'Host', (host['name'] ?? '').toString(), 'Open account', () => open(host))
            else
              tile(
                Icons.work_rounded,
                'Host',
                host == null ? 'Bring customers to restaurants and earn' : 'Waiting for approval',
                host == null ? 'Sign up' : 'Open account',
                () {
                  Navigator.of(sheetContext).pop();
                  MarketNav.hostDashboard(context);
                },
              ),
          ]),
        ),
      );
    },
  );
}

/// "Delete my account": erases this customer account for good after typing
/// DELETE (POST /auth/me/delete). Orders and payments stay in the books without
/// personal details; businesses and delivery accounts on the number stay.
class DeleteAccountPanel extends StatefulWidget {
  const DeleteAccountPanel({super.key, this.onDeleted});

  final VoidCallback? onDeleted;

  @override
  State<DeleteAccountPanel> createState() => _DeleteAccountPanelState();
}

class _DeleteAccountPanelState extends State<DeleteAccountPanel> {
  bool _open = false;
  bool _busy = false;
  String? _error;
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  bool get _ready => _confirm.text.trim().toUpperCase() == 'DELETE';

  Future<void> _delete() async {
    if (!_ready || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = context.read<CustomerApi>();
    final session = context.read<CustomerSession>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await api.deleteMyAccount();
      await session.logout();
      messenger.showSnackBar(SnackBar(content: Text(tr('Your account was deleted.'))));
      widget.onDeleted?.call();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final red = K.tone(const Color(0xFFB91C1C));
    return Panel(
      border: K.tone(const Color(0xFFFECACA)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Delete my account', style: kText(15, weight: FontWeight.w900, color: red)),
        const SizedBox(height: 4),
        Text(
          'Your name, phone number, email, addresses, saved dishes and messages are removed for good. This cannot be undone.',
          style: kText(12, color: K.stone500, height: 1.4),
        ),
        const SizedBox(height: 10),
        if (!_open)
          OutlineAction(label: 'Delete my account', icon: Icons.delete_outline, color: red, onTap: () => setState(() => _open = true))
        else ...[
          for (final line in const [
            'Orders still in progress and refunds not yet paid must finish first.',
            'Your host profile closes too. Withdraw your host earnings first.',
            'Restaurants, shops and delivery accounts on your number are not deleted.',
            'You can join again later with the same number as a new account.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('• $line', style: kText(12, color: K.stone500, height: 1.35)),
            ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('delete-confirm'),
            controller: _confirm,
            onChanged: (_) => setState(() {}),
            autocorrect: false,
            decoration: InputDecoration(labelText: tr('Type DELETE to confirm')),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Notice(_error!, icon: Icons.error_outline),
          ],
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: red, foregroundColor: Colors.white),
            onPressed: _ready && !_busy ? _delete : null,
            icon: const Icon(Icons.delete_forever_outlined),
            label: Text(_busy ? 'Deleting…' : 'Delete my account for good'),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _open = false;
                      _confirm.clear();
                      _error = null;
                    }),
            child: const Text('Keep my account'),
          ),
        ],
      ]),
    );
  }
}
