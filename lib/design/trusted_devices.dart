import 'package:flutter/material.dart' hide Text;

import '../api/api_client.dart';
import '../i18n/kl_text.dart';
import 'tokens.dart';

/// "Signed-in devices" (the website's TrustedDevices): every phone or browser
/// where this account is signed in. Each one can be signed out on its own, or
/// all but this one at once. A plain widget on an [ApiClient], so every role
/// uses it with its own token: [prefix] is '' (customer), '/vendor',
/// '/driver' or '/admin', in front of `/auth/sessions`.
class TrustedDevicesCard extends StatefulWidget {
  const TrustedDevicesCard({super.key, required this.client, this.prefix = '', this.onSignedOutHere, this.framed = true});

  final ApiClient client;
  final String prefix;

  /// Signing out this device itself: the role's sign-out.
  final VoidCallback? onSignedOutHere;

  /// Draws its own card; false when the page already puts it in one.
  final bool framed;

  @override
  State<TrustedDevicesCard> createState() => _TrustedDevicesCardState();
}

class _TrustedDevicesCardState extends State<TrustedDevicesCard> {
  List<Map<String, dynamic>> devices = [];
  bool loading = true;
  String busy = '';
  String error = '';
  String notice = '';

  String get _base => '${widget.prefix}/auth/sessions';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await widget.client.request(_base);
      final list = result is Map ? result['sessions'] : null;
      if (!mounted) return;
      setState(() {
        devices = [for (final d in (list is List ? list : const [])) if (d is Map) Map<String, dynamic>.from(d)];
        error = '';
      });
    } catch (e) {
      if (mounted) setState(() => error = e is ApiException ? e.message : 'Could not load your devices.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _signOut(Map<String, dynamic> device) async {
    setState(() {
      busy = '${device['id']}';
      error = '';
      notice = '';
    });
    try {
      await widget.client.request('$_base/${ApiClient.id('${device['id']}')}', method: 'DELETE');
      if (device['current'] == true) {
        widget.onSignedOutHere?.call();
        return;
      }
      if (mounted) setState(() => notice = '${device['device']} was signed out. It needs a new code to sign in again.');
      await _load();
    } catch (e) {
      if (mounted) setState(() => error = e is ApiException ? e.message : 'Could not sign that device out.');
    } finally {
      if (mounted) setState(() => busy = '');
    }
  }

  Future<void> _signOutOthers() async {
    setState(() {
      busy = 'others';
      error = '';
      notice = '';
    });
    try {
      final result = await widget.client.request('$_base/revoke-others', method: 'POST', body: const <String, dynamic>{});
      final revoked = result is Map ? result['revoked'] : null;
      if (mounted) setState(() => notice = revoked != null && revoked != 0 && revoked != false ? 'Every other device was signed out.' : 'No other device was signed in.');
      await _load();
    } catch (e) {
      if (mounted) setState(() => error = e is ApiException ? e.message : 'Could not sign the other devices out.');
    } finally {
      if (mounted) setState(() => busy = '');
    }
  }

  static String _when(Object? value) {
    final date = DateTime.tryParse('${value ?? ''}')?.toLocal();
    if (date == null) return '';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String two(int n) => n.toString().padLeft(2, '0');
    return '${date.day} ${months[date.month - 1]} ${date.year}, ${two(date.hour)}:${two(date.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = KLColors.of(Theme.of(context).brightness);
    final others = devices.where((d) => d['current'] != true).length;
    final content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('Signed-in devices', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.ink)),
      const SizedBox(height: 4),
      Text(
        widget.prefix == '/admin'
            ? 'Where your administrator account is signed in. Admin sessions end after 12 hours, or 30 minutes without use.'
            : 'A device stays signed in for 30 days after you enter a sign-in code on it. New devices always need a code.',
        style: TextStyle(fontSize: 12, color: c.inkSecondary),
      ),
      const SizedBox(height: 12),
      if (loading)
        Text('Loading…', style: TextStyle(fontSize: 12, color: c.inkTertiary))
      else ...[
        for (final device in devices)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              Icon(
                device['client'] == 'app' || RegExp('iPhone|Android|app', caseSensitive: false).hasMatch('${device['device']}') ? Icons.smartphone_outlined : Icons.laptop_outlined,
                size: 20,
                color: c.inkTertiary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text('${device['device'] ?? ''}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink)),
                    if (device['current'] == true)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: c.successSoft, borderRadius: BorderRadius.circular(99)),
                        child: Text('This device', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.success)),
                      ),
                  ]),
                  Text('Last used ${_when(device['last_used_at'])} · Signed in until ${_when(device['expires_at'])}', style: TextStyle(fontSize: 12, color: c.inkTertiary)),
                ]),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: busy.isNotEmpty ? null : () => _signOut(device),
                icon: const Icon(Icons.logout, size: 14),
                label: Text(busy == '${device['id']}' ? 'Signing out…' : 'Sign out'),
              ),
            ]),
          ),
        if (devices.isEmpty && error.isEmpty) Text('No signed-in devices.', style: TextStyle(fontSize: 12, color: c.inkTertiary)),
      ],
      if (notice.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(notice, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.success))),
      if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.danger))),
      if (others > 0)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: c.danger, side: BorderSide(color: c.danger.withValues(alpha: 0.5))),
              onPressed: busy.isNotEmpty ? null : _signOutOthers,
              icon: const Icon(Icons.logout, size: 16),
              label: Text(busy == 'others' ? 'Signing out…' : 'Sign out all other devices'),
            ),
          ),
        ),
    ]);
    if (!widget.framed) return content;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: c.line)),
      child: content,
    );
  }
}
