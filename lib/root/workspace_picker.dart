import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart' show Json;
import '../core/storage/token_store.dart';
import 'role_switcher.dart';

Future<void> activateWorkspaceToken({
  required RoleSwitcher switcher,
  required String type,
  required Json response,
}) async {
  final token = (response['token'] ?? '').toString();
  if (token.isEmpty)
    throw StateError('The workspace switch did not return a session token.');

  final AppRole role;
  switch (type) {
    case 'customer':
    case 'host':
      await const FlutterSecureStorage().write(
        key: 'ofk_access_token',
        value: token,
      );
      role = AppRole.marketplace;
      break;
    case 'vendor':
      await SecureTokenStore(null, SecureTokenStore.vendorKey).write(token);
      role = AppRole.vendor;
      break;
    case 'driver':
      await SecureTokenStore(null, SecureTokenStore.driverKey).write(token);
      role = AppRole.driver;
      break;
    default:
      throw StateError('Unsupported workspace type: $type');
  }
  switcher.open(role);
}

Future<void> showWorkspacePicker(
  BuildContext context, {
  required Future<List<Json>> Function() loadWorkspaces,
  required Future<void> Function(Json workspace) onSelect,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) =>
        _WorkspacePicker(loadWorkspaces: loadWorkspaces, onSelect: onSelect),
  );
}

class _WorkspacePicker extends StatefulWidget {
  const _WorkspacePicker({
    required this.loadWorkspaces,
    required this.onSelect,
  });

  final Future<List<Json>> Function() loadWorkspaces;
  final Future<void> Function(Json workspace) onSelect;

  @override
  State<_WorkspacePicker> createState() => _WorkspacePickerState();
}

class _WorkspacePickerState extends State<_WorkspacePicker> {
  List<Json> _workspaces = [];
  String? _error;
  String? _busyId;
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
      final workspaces = await widget.loadWorkspaces();
      if (mounted) setState(() => _workspaces = workspaces);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _select(Json workspace) async {
    final id = (workspace['id'] ?? '').toString();
    if (id.isEmpty) {
      setState(() => _error = 'This workspace has no valid membership ID.');
      return;
    }
    setState(() {
      _busyId = id;
      _error = null;
    });
    try {
      await widget.onSelect(workspace);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Switch workspace',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Your other KitchenLink accounts stay signed in.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_workspaces.isEmpty)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'No linked workspaces found. Sign in with your verified phone to link another account.',
                ),
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.6,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final workspace in _workspaces)
                      ListTile(
                        leading: Icon(switch ((workspace['type'] ?? '')
                            .toString()) {
                          'vendor' => Icons.storefront_outlined,
                          'driver' => Icons.delivery_dining_outlined,
                          'host' => Icons.event_available_outlined,
                          _ => Icons.person_outline,
                        }),
                        title: Text(
                          (workspace['name'] ?? 'Workspace').toString(),
                        ),
                        subtitle: Text(
                          '${workspace['label'] ?? workspace['type'] ?? 'Customer'}${workspace['current'] == true ? ' · Open now' : ''}${workspace['status'] == 'pending' ? ' · Waiting for approval' : ''}${workspace['membership_status'] == 'invited' ? ' · invitation pending' : ''}',
                        ),
                        trailing: workspace['membership_status'] == 'invited'
                            ? const Text('Invited')
                            : _busyId == workspace['id']
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.arrow_forward_rounded),
                        onTap:
                            _busyId == null &&
                                workspace['membership_status'] != 'invited'
                            ? () => _select(workspace)
                            : null,
                      ),
                  ],
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
