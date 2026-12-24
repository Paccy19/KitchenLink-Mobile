import '../../i18n/language.dart';
import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../client_theme.dart';
import '../customer_api.dart';
import '../customer_session.dart';
import '../market_models.dart';
import '../market_nav.dart';
import '../market_state.dart';
import '../models.dart';
import '../../api/api_client.dart' show Json;
import '../../core/storage/token_store.dart';
import '../../root/role_switcher.dart';
import '../widgets/cards.dart';
import '../widgets/market_ui.dart';
import '../widgets/password_sign_in.dart' show LoginSettingsPanel;
import '../widgets/sign_out.dart';
import '../../design/trusted_devices.dart';
import 'account_switch.dart';
import 'cart_sheet.dart';
import 'checkout_screen.dart';
import 'kitchen_screen.dart';

/// Saved for later (the website's `/wishlist`): each dish with its kitchen,
/// "Add to cart", details and remove.
class WishlistScreen extends StatelessWidget {
  const WishlistScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final wishlist = context.watch<Wishlist>();
    final media = context.read<CustomerApi>().media;
    final items = wishlist.items;
    return MarketPage(
      title: 'Your wishlist',
      subtitle:
          '${items.length} ${items.length == 1 ? 'dish' : 'dishes'} saved',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (wishlist.error != null) ...[
            Notice(wishlist.error!, icon: Icons.error_outline),
            const SizedBox(height: 10),
          ],
          if (items.isEmpty)
            EmptyCard(
              icon: Icons.favorite_border,
              title: 'Your wishlist is empty',
              message:
                  'Save dishes from a kitchen menu and they will be waiting for you here.',
              actionLabel: 'Explore kitchens',
              onAction: () => MarketNav.kitchens(context),
            )
          else
            for (final entry in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Panel(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => showDishSheet(
                          context,
                          entry.dish,
                          entry.kitchen,
                          showKitchenLink: true,
                        ),
                        child: SizedBox(
                          width: 84,
                          child: NetImage(
                            url: media(entry.dish.image),
                            aspect: 1,
                            radius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GestureDetector(
                              onTap: () => showDishSheet(
                                context,
                                entry.dish,
                                entry.kitchen,
                                showKitchenLink: true,
                              ),
                              child: Text(
                                entry.dish.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: kText(14, weight: w900),
                              ),
                            ),
                            GestureDetector(
                              onTap: () =>
                                  MarketNav.kitchen(context, entry.kitchen.id),
                              child: Text(
                                entry.kitchen.name,
                                style: kText(
                                  12,
                                  weight: FontWeight.w600,
                                  color: K.brown500,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    formatRwf(entry.dish.price),
                                    style: kText(
                                      14,
                                      weight: w900,
                                      color: K.brown750,
                                    ),
                                  ),
                                ),
                                GradientButton(
                                  label: entry.dish.isAvailable
                                      ? 'Add to cart'
                                      : 'Sold out',
                                  icon: Icons.shopping_bag_outlined,
                                  expand: false,
                                  height: 34,
                                  fontSize: 11.5,
                                  padding: 12,
                                  onTap: entry.dish.isAvailable
                                      ? () => addDishToCart(
                                          context,
                                          entry.dish,
                                          entry.kitchen,
                                        )
                                      : null,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: trn('Remove ${entry.dish.name} from wishlist'),
                        onPressed: () {
                          wishlist.remove(entry.dish.id);
                          showMarketSnack(
                            context,
                            '${entry.dish.name} removed from your wishlist',
                          );
                        },
                        icon: Icon(Icons.delete_outline, color: K.stone400),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// The customer's profile (the website's `/profile`): photo, name, phone and
/// email, order history, and the saved delivery addresses.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.myAccounts = false});

  /// "My accounts" from the account menu: opens on that card (the website's
  /// `/profile#my-accounts`), where Switch account is.
  final bool myAccounts;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _editing = false;
  bool _saving = false;
  bool _uploading = false;
  String? _error;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _code = TextEditingController();

  final _myAccountsKey = GlobalKey();

  /// A new phone or email waiting for its code (the old one stays until then).
  _PendingContact? _pending;
  bool _verifying = false;
  String? _verifyError;

  @override
  void initState() {
    super.initState();
    if (widget.myAccounts) {
      // After the first frames, so the card is laid out before scrolling to it.
      Future<void>.delayed(const Duration(milliseconds: 150), () {
        final target = _myAccountsKey.currentContext;
        if (mounted && target != null && target.mounted) {
          Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 300), alignment: 0.05);
        }
      });
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  void _startEditing(CustomerSession session) {
    _name.text = session.name;
    _phone.text = localPhone(session.phone);
    _email.text = session.email;
    setState(() {
      _editing = true;
      _error = null;
    });
  }

  /// The name saves straight away (and removing the email). A new phone or
  /// email is saved only after the code sent to it is entered: the server
  /// refuses another customer's number or address, and keeps the old one
  /// until then.
  Future<void> _save() async {
    final session = context.read<CustomerSession>();
    if (_name.text.trim().length < 2)
      return setState(() => _error = 'Enter your full name.');
    final phone = _phone.text.trim();
    if (phone.isNotEmpty && !isRwandaPhone(phone))
      return setState(
        () => _error = 'Enter a valid Rwandan phone number (e.g. 0788123456).',
      );
    final email = _email.text.trim();
    if (email.isNotEmpty &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email))
      return setState(() => _error = 'Enter a valid email address.');
    final phoneChanged =
        phone.isNotEmpty && localPhone(phone) != localPhone(session.phone);
    final emailChanged =
        email.isNotEmpty && email.toLowerCase() != session.email.toLowerCase();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await session.updateProfile(
        newName: _name.text.trim(),
        newEmail: email.isEmpty && session.email.isNotEmpty ? '' : null,
      );
      if (phoneChanged) {
        await _requestCode(isEmail: false, target: phone);
      } else if (emailChanged) {
        await _requestCode(isEmail: true, target: email);
      }
      if (mounted) setState(() => _editing = false);
    } catch (e) {
      // e.g. "This phone number is already associated with another customer account…"
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Sends the code that proves a new phone or email (or the current, unverified email).
  Future<void> _requestCode({
    required bool isEmail,
    required String target,
  }) async {
    final session = context.read<CustomerSession>();
    final sent = isEmail
        ? await session.startEmailVerification(target)
        : await session.startPhoneChange(target);
    if (!mounted) return;
    _code.clear();
    setState(() {
      _verifyError = null;
      _pending = _PendingContact(
        isEmail: isEmail,
        sentTo: sent.sentTo,
        devOtp: sent.devOtp,
      );
    });
  }

  Future<void> _requestCodeOrSay({
    required bool isEmail,
    required String target,
  }) async {
    try {
      await _requestCode(isEmail: isEmail, target: target);
    } catch (e) {
      if (mounted) showMarketSnack(context, e.toString());
    }
  }

  Future<void> _confirmCode() async {
    final pending = _pending;
    if (pending == null || _verifying) return;
    if (!RegExp(r'^\d{6}$').hasMatch(_code.text.trim()))
      return setState(() => _verifyError = 'Enter the 6-digit code.');
    setState(() {
      _verifying = true;
      _verifyError = null;
    });
    final session = context.read<CustomerSession>();
    try {
      if (pending.isEmail) {
        await session.confirmEmailVerification(_code.text);
      } else {
        await session.confirmPhoneChange(_code.text);
      }
      if (!mounted) return;
      setState(() => _pending = null);
      showMarketSnack(
        context,
        pending.isEmail ? 'Email verified.' : 'Phone number changed.',
      );
    } catch (e) {
      if (mounted) {
        _code.clear();
        setState(() => _verifyError = e.toString());
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  /// A new photo, shrunk first (phone photos are far bigger than the 1 MB upload limit).
  Future<void> _pickPhoto() async {
    final session = context.read<CustomerSession>();
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );
      if (file == null) return;
      setState(() => _uploading = true);
      final bytes = await file.readAsBytes();
      final type = file.name.toLowerCase().endsWith('.png') ? 'png' : 'jpeg';
      await session.updateProfile(
        avatarBase64: 'data:image/$type;base64,${base64Encode(bytes)}',
      );
    } catch (e) {
      if (mounted) showMarketSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<CustomerSession>();
    if (!session.isSignedIn) {
      return MarketPage(
        title: 'My profile',
        body: SignInPrompt(
          icon: Icons.person_outline,
          title: 'Sign in to see your profile',
          message: 'Your details and saved addresses show up here.',
          onSignIn: () => MarketNav.requireSignIn(context),
        ),
      );
    }
    final media = context.read<CustomerApi>().media;
    final avatar = media(session.avatarUrl);
    final initials = session.name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    return MarketPage(
      title: 'My profile',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Panel(
            child: Column(
              children: [
                Stack(
                  children: [
                    CircleAvatar(
                      radius: 44,
                      backgroundColor: K.brown100,
                      backgroundImage: avatar == null
                          ? null
                          : NetworkImage(avatar),
                      child: avatar == null
                          ? Text(
                              initials.isEmpty ? '?' : initials,
                              style: kText(26, weight: w900, color: K.brown700),
                            )
                          : null,
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Material(
                        color: K.fillBrown700,
                        shape: const CircleBorder(
                          side: BorderSide(color: Colors.white, width: 2),
                        ),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _uploading ? null : _pickPhoto,
                          child: Padding(
                            padding: const EdgeInsets.all(7),
                            child: _uploading
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(
                                    Icons.photo_camera_outlined,
                                    size: 15,
                                    color: Colors.white,
                                    semanticLabel: 'Upload profile picture',
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(session.name, style: kDisplay(26)),
                Text(
                  [
                    session.phone,
                    session.email,
                  ].where((s) => s.isNotEmpty).join(' · '),
                  style: kText(12, color: K.stone500),
                ),
                // Unverified details never sign in or receive delivery codes.
                if (session.email.isNotEmpty &&
                    !session.emailVerified &&
                    _pending == null)
                  TextButton(
                    onPressed: () =>
                        _requestCodeOrSay(isEmail: true, target: session.email),
                    child: Text(
                      'Email not verified: send a code to verify it',
                      style: kText(
                        12,
                        weight: FontWeight.w700,
                        color: K.tone(const Color(0xFFB45309)),
                      ),
                    ),
                  ),
                if (session.pendingPhone.isNotEmpty && _pending == null)
                  TextButton(
                    onPressed: () => _requestCodeOrSay(
                      isEmail: false,
                      target: session.pendingPhone,
                    ),
                    child: Text(
                      'Verify your phone number ${localPhone(session.pendingPhone)}',
                      style: kText(
                        12,
                        weight: FontWeight.w700,
                        color: K.tone(const Color(0xFFB45309)),
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                StatusPill(
                  'Verified Customer Account',
                  background: K.tone(const Color(0xFFD1FAE5)),
                  foreground: K.tone(const Color(0xFF065F46)),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlineAction(
                      label: 'Order History',
                      icon: Icons.receipt_long_outlined,
                      onTap: () => MarketNav.orders(context),
                    ),
                    OutlineAction(
                      label: _editing ? 'Cancel' : 'Edit Profile',
                      icon: Icons.edit_outlined,
                      color: K.brown700,
                      onTap: () => _editing
                          ? setState(() => _editing = false)
                          : _startEditing(session),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          IdentityWorkspacesPanel(key: _myAccountsKey),
          if (_pending != null) ...[
            const SizedBox(height: 14),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _pending!.isEmail
                        ? 'Verify your email address'
                        : 'Verify your new phone number',
                    style: kText(15, weight: w900),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Enter the code we sent to ${_pending!.sentTo}. '
                    '${_pending!.isEmail ? 'Delivery codes are only sent to a verified email.' : 'Your current number stays on your account until then.'}',
                    style: kText(12, color: K.stone500, height: 1.4),
                  ),
                  if (_pending!.devOtp.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Notice(
                      'Development code: ${_pending!.devOtp}',
                      tone: NoticeTone.warning,
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    maxLength: 6,
                    decoration: marketInput(
                      '6-digit code',
                    ).copyWith(counterText: trn('')),
                    onSubmitted: (_) => _confirmCode(),
                  ),
                  if (_verifyError != null) ...[
                    const SizedBox(height: 8),
                    Notice(_verifyError!),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: GradientButton(
                          label: _verifying ? 'Verifying…' : 'Verify',
                          onTap: _verifying ? null : _confirmCode,
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlineAction(
                        label: 'Later',
                        onTap: () => setState(() => _pending = null),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (_editing) ...[
            const SizedBox(height: 14),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Edit Personal Details', style: kText(15, weight: w900)),
                  const SizedBox(height: 12),
                  const FieldLabel('Full name'),
                  TextField(
                    controller: _name,
                    maxLength: 60,
                    textCapitalization: TextCapitalization.words,
                    decoration: marketInput(
                      'Your name',
                    ).copyWith(counterText: trn('')),
                  ),
                  const SizedBox(height: 10),
                  const FieldLabel('Phone number'),
                  TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    decoration: marketInput('0788123456'),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'A new phone number or email is saved after you enter the code we send to it.',
                      style: kText(11, color: K.stone400),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const FieldLabel('Email'),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: marketInput('name@example.com'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Notice(_error!),
                  ],
                  const SizedBox(height: 14),
                  GradientButton(
                    label: _saving ? 'Saving…' : 'Save Changes',
                    onTap: _saving ? null : _save,
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          const LoginSettingsPanel(),          const SizedBox(height: 14),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Saved Addresses (${session.addresses.length})',
                        style: kText(15, weight: w900),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => showAddressForm(context),
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(
                        'Add Address',
                        style: kText(
                          12,
                          weight: FontWeight.w700,
                          color: K.brown700,
                        ),
                      ),
                    ),
                  ],
                ),
                if (session.addresses.isEmpty)
                  Text(
                    'No saved addresses yet. Add one to check out faster.',
                    style: kText(12, color: K.stone500),
                  )
                else
                  for (final address in session.addresses)
                    Container(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: address.isDefault ? K.brown50 : K.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: address.isDefault ? K.brown200 : K.stone200,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 18,
                            color: K.brown500,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      address.title,
                                      style: kText(13.5, weight: w900),
                                    ),
                                    if (address.isDefault) ...[
                                      const SizedBox(width: 6),
                                      StatusPill(
                                        'Default',
                                        background: K.brown100,
                                        foreground: K.brown850,
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  address.street,
                                  style: kText(12.5, color: K.stone700),
                                ),
                                Text(
                                  '${address.district}, Kigali',
                                  style: kText(12, color: K.stone500),
                                ),
                                if (address.instructions.isNotEmpty)
                                  Text(
                                    'Note: ${address.instructions}',
                                    style: kText(11.5, color: K.stone500),
                                  ),
                                const SizedBox(height: 6),
                                address.isDefault
                                    ? Text(
                                        'Primary location',
                                        style: kText(
                                          11,
                                          weight: FontWeight.w700,
                                          color: K.forest700,
                                        ),
                                      )
                                    : GestureDetector(
                                        onTap: () => session.setDefaultAddress(
                                          address.id,
                                        ),
                                        child: Text(
                                          'Set as Default',
                                          style: kText(
                                            11.5,
                                            weight: FontWeight.w700,
                                            color: K.brown700,
                                          ),
                                        ),
                                      ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: trn('Delete ${address.title}'),
                            onPressed: () => session.deleteAddress(address.id),
                            icon: Icon(Icons.delete_outline, color: K.stone400),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Panel(
            // Its own Material, so the rows' tap ripple shows on the card.
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (final (icon, label, onTap) in [
                    (
                      Icons.favorite_border,
                      'Saved dishes',
                      () => MarketNav.wishlist(context),
                    ),
                    (
                      Icons.school_outlined,
                      'My programme applications',
                      () => MarketNav.myApplications(context),
                    ),
                    (
                      Icons.event_seat_outlined,
                      'My table bookings',
                      () => MarketNav.tableBookings(context),
                    ),
                    (
                      Icons.qr_code_scanner,
                      'Scan a table QR code',
                      () => MarketNav.scanTable(context),
                    ),
                    (
                      Icons.chat_bubble_outline,
                      'Messages',
                      () => MarketNav.messages(context),
                    ),
                    (
                      Icons.people_alt_outlined,
                      'My Neighbour',
                      () => MarketNav.neighbour(context),
                    ),
                    (
                      Icons.support_agent,
                      'Help & Support',
                      () => MarketNav.support(context),
                    ),
                  ])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(icon, color: K.brown700),
                      title: Text(
                        label,
                        style: kText(13.5, weight: FontWeight.w700),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: onTap,
                    ),
                ],
              ),
            ),
          ),
          // Where this account is signed in (the website's TrustedDevices).
          const SizedBox(height: 14),
          Panel(
            child: TrustedDevicesCard(
              client: context.read<CustomerSession>().client,
              framed: false,
              onSignedOutHere: () => context.read<CustomerSession>().logout(),
            ),
          ),
          // Signing out from the profile too (not only from the account menu).
          const SizedBox(height: 14),
          SignOutPanel(
            onSignedOut: () {
              if (Navigator.of(context).canPop()) Navigator.of(context).pop();
            },
          ),
          const SizedBox(height: 14),
          DeleteAccountPanel(
            onDeleted: () {
              if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
            },
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// A phone or email waiting for its verification code.
class _PendingContact {
  const _PendingContact({
    required this.isEmail,
    required this.sentTo,
    required this.devOtp,
  });

  final bool isEmail;
  final String sentTo;
  final String devOtp;
}

class IdentityWorkspacesPanel extends StatefulWidget {
  const IdentityWorkspacesPanel({super.key});

  @override
  State<IdentityWorkspacesPanel> createState() =>
      _IdentityWorkspacesPanelState();
}

class _IdentityWorkspacesPanelState extends State<IdentityWorkspacesPanel> {
  List<Json> _workspaces = [];
  String? _error;
  String? _switchingId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await context.read<CustomerApi>().workspaces();
      final items = result['workspaces'];
      if (!mounted) return;
      setState(() {
        _workspaces = items is List
            ? items
                  .whereType<Map>()
                  .map((item) => item.cast<String, dynamic>())
                  .toList()
            : [];
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _switch(Json workspace) async {
    final id = (workspace['id'] ?? '').toString();
    final type = (workspace['type'] ?? '').toString();
    if (workspace['membership_status'] == 'invited') {
      setState(
        () =>
            _error = 'Accept this workspace invitation before switching to it.',
      );
      return;
    }
    if (id.isEmpty) {
      setState(() => _error = 'This workspace has no valid membership ID.');
      return;
    }
    setState(() {
      _switchingId = id;
      _error = null;
    });
    try {
      final result = await context.read<CustomerApi>().switchWorkspace(id);
      final token = (result['token'] ?? '').toString();
      if (token.isEmpty)
        throw StateError(
          'The workspace switch did not return a session token.',
        );

      switch (type) {
        case 'customer':
          await context.read<CustomerSession>().activateWorkspaceSession(
            result,
          );
          if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
          break;
        case 'host':
          await context.read<CustomerSession>().activateWorkspaceSession(
            result,
          );
          if (mounted)
            await MarketNav.hostDashboard(context, replaceStack: true);
          break;
        case 'vendor':
          await SecureTokenStore(null, SecureTokenStore.vendorKey).write(token);
          if (mounted) {
            final switcher = RoleSwitcher.maybeOf(context);
            if (switcher == null)
              throw StateError('The app role switcher is unavailable.');
            switcher.open(AppRole.vendor);
          }
          break;
        case 'driver':
          await SecureTokenStore(null, SecureTokenStore.driverKey).write(token);
          if (mounted) {
            final switcher = RoleSwitcher.maybeOf(context);
            if (switcher == null)
              throw StateError('The app role switcher is unavailable.');
            switcher.open(AppRole.driver);
          }
          break;
        default:
          throw StateError('Unsupported workspace type: $type');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _switchingId = null);
    }
  }

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('My accounts', style: kText(15, weight: w900)),
            ),
            IconButton(
              tooltip: 'Refresh workspaces',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        Text(
          'Everything on your phone number: open any of them without signing in again.',
          style: kText(12, color: K.stone500),
        ),
        const SizedBox(height: 8),
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(8),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (_workspaces.isEmpty)
          Text(
            'No linked workspaces yet. Sign in to another account with your verified phone to link it.',
            style: kText(12, color: K.stone500),
          )
        else
          for (final workspace in _workspaces)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(switch ((workspace['type'] ?? '').toString()) {
                'vendor' => Icons.storefront_outlined,
                'driver' => Icons.delivery_dining_outlined,
                'host' => Icons.event_available_outlined,
                _ => Icons.person_outline,
              }, color: K.brown700),
              title: Text(
                (workspace['name'] ?? 'Workspace').toString(),
                style: kText(13, weight: FontWeight.w800),
              ),
              subtitle: Text(
                '${(workspace['type'] ?? 'customer').toString()} · ${(workspace['role'] ?? 'owner').toString()}${workspace['membership_status'] == 'invited' ? ' · invitation pending' : ''}',
                style: kText(11, color: K.stone500),
              ),
              trailing: workspace['membership_status'] == 'invited'
                  ? Text(
                      'Invited',
                      style: kText(
                        11,
                        weight: FontWeight.w700,
                        color: K.stone500,
                      ),
                    )
                  : _switchingId == workspace['id']
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : IconButton(
                      tooltip:
                          'Open ${(workspace['name'] ?? 'workspace').toString()}',
                      onPressed: _switchingId == null
                          ? () => _switch(workspace)
                          : null,
                      icon: const Icon(Icons.arrow_forward_rounded),
                    ),
            ),
        if (_error != null) ...[
          const SizedBox(height: 6),
          Notice(_error!, icon: Icons.error_outline),
        ],
        const SizedBox(height: 8),
        // Every kind of account: open one you have, sign up for one you don't.
        GradientButton(
          label: 'Switch account',
          onTap: _switchingId == null
              ? () => showAccountTypeChooser(
                  context,
                  workspaces: _workspaces,
                  openWorkspace: _switch,
                )
              : null,
        ),
        const SizedBox(height: 8),
        OutlineAction(
          label: 'Host dashboard / application',
          icon: Icons.event_available_outlined,
          onTap: _switchingId == null
              ? () => MarketNav.hostDashboard(context)
              : null,
        ),
      ],
    ),
  );
}
