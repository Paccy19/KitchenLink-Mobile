import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'floor_screens.dart' show selectField;
import 'ops_kit.dart';
import 'reservations_screen.dart' show pickRwandaDateTime, rwandaClock, rwandaDay;

/// "Aline Uwase" → "aline.uwase" (the server says if it's taken).
String suggestUsername(String name) {
  const accents = {'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ç': 'c', 'ñ': 'n'};
  final plain = name.toLowerCase().split('').map((c) => accents[c] ?? c).join();
  var out = plain.replaceAll(RegExp(r'[^a-z0-9]+'), '.').replaceAll(RegExp(r'^\.+|\.+$'), '');
  if (out.length > 32) out = out.substring(0, 32);
  return out.isEmpty ? 'staff' : out;
}

/// Staff & roles (the website's VendorStaffPage): employee accounts and the
/// roles that decide what each one may do, schedules and attendance.
class StaffScreen extends ConsumerStatefulWidget {
  const StaffScreen({super.key});

  @override
  ConsumerState<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends ConsumerState<StaffScreen> {
  String? tab;

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    final tabs = {
      if (ws.canIn('staff.view')) 'staff': 'Employees',
      if (ws.canIn('roles.view') || ws.canIn('staff.view')) 'roles': 'Roles',
      if (ws.canIn('staff.schedules')) 'shifts': 'Schedules',
    };
    final current = tabs.containsKey(tab) ? tab! : (tabs.isEmpty ? 'staff' : tabs.keys.first);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Staff & roles'),
        actions: [
          if (ws.canIn('staff.attendance'))
            TextButton.icon(onPressed: () => context.push('/attendance'), icon: const Icon(Icons.how_to_reg_outlined, size: 18), label: const Text('Attendance')),
        ],
      ),
      body: Column(children: [
        if (tabs.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SizedBox(width: double.infinity, child: Segments<String>(value: current, options: tabs, onChanged: (v) => setState(() => tab = v))),
          ),
        Expanded(
          child: switch (current) {
            'roles' => const _RolesTab(),
            'shifts' => const _ShiftsTab(),
            _ => const _StaffTab(),
          },
        ),
      ]),
    );
  }
}

class _StaffTab extends ConsumerStatefulWidget {
  const _StaffTab();

  @override
  ConsumerState<_StaffTab> createState() => _StaffTabState();
}

class _StaffTabState extends ConsumerState<_StaffTab> with OpsPage {
  List<Json> roles = const [];

  @override
  Future<Object?> fetch() async {
    try {
      roles = asJsonList(asJson(await api.get('/vendor/roles'))['roles']);
    } catch (_) {
      // Roles are only needed for the form; the list still shows.
    }
    return api.get('/vendor/staff');
  }

  String _id(Json s) => Uri.encodeComponent(str(s['id']));

  Future<void> _showCredentials(String name, Object? credentials) async {
    final c = asJson(credentials);
    if (c['password'] == null || !mounted) return;
    await showModalBottomSheet<void>(context: context, showDragHandle: true, builder: (_) => _CredentialsSheet(name: name, credentials: c));
  }

  Future<void> _edit(Json? member) async {
    final saved = await Navigator.of(context).push<Json>(MaterialPageRoute(builder: (_) => _StaffForm(member: member, roles: roles)));
    if (saved == null) return;
    await load(silent: true);
    if (saved['credentials'] != null) {
      await _showCredentials(str(saved['name']), saved['credentials']);
    } else if (mounted) {
      showSuccess(context, 'Saved.');
    }
  }

  Future<void> _newPassword(Json s) async {
    final yes = await confirm(context, title: 'New password for ${str(s['name'])}?', message: 'Their old password stops working and they are signed out.', confirmLabel: 'Make a new password');
    if (!yes) return;
    final saved = await run('p:${s['id']}', () => api.patch('/vendor/staff/${_id(s)}', data: {'generate_password': true, if (strOrNull(s['username']) == null) 'username': suggestUsername(str(s['name']))}));
    if (saved != null) await _showCredentials(str(asJson(saved)['name']), asJson(saved)['credentials']);
  }

  Future<void> _invite(Json s) async {
    final by = [if (strOrNull(s['phone']) != null) 'SMS', if (strOrNull(s['email']) != null) 'email'].join(' and ');
    final yes = await confirm(context, title: 'Send ${str(s['name'])} new sign-in details by $by?', message: 'A new password is made and sent to them.', confirmLabel: 'Send');
    if (!yes) return;
    final r = await run('i:${s['id']}', () => api.post('/vendor/staff/${_id(s)}/invite'));
    if (r != null) await _showCredentials(str(s['name']), asJson(r)['credentials']);
  }

  @override
  Widget build(BuildContext context) {
    final me = asJson(ws.raw['actor'])['type'] == 'staff' ? str(asJson(ws.raw['actor'])['id']) : null;
    return Scaffold(
      floatingActionButton: ws.canIn('staff.create') ? FloatingActionButton.extended(onPressed: () => _edit(null), icon: const Icon(Icons.person_add_alt), label: const Text('Add employee')) : null,
      body: body((json) {
        final staff = asJsonList(json['staff']);
        if (staff.isEmpty) {
          return [const EmptyState(icon: Icons.people_outline, title: 'No employees yet', message: 'Add your team so each person signs in with their own account and sees only their work.')];
        }
        final small = Theme.of(context).textTheme.bodySmall;
        return [
          for (final s in staff)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Opacity(
                opacity: boolOf(s['is_active'], true) ? 1 : 0.6,
                child: AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(str(s['name']), style: const TextStyle(fontWeight: FontWeight.w900)),
                      if (boolOf(s['is_admin'])) const StatusChip(label: 'Administrator', tone: Tone.brand, dense: true, icon: Icons.verified_user_outlined),
                      if (!boolOf(s['is_active'], true)) const StatusChip(label: 'Deactivated', tone: Tone.danger, dense: true),
                    ]),
                    Text(
                      [if (strOrNull(s['username']) != null) '@${s['username']}', str(s['job_title']), str(s['phone']), str(s['email'])].where((x) => x.isNotEmpty).join(' · '),
                      style: small,
                    ),
                    const SizedBox(height: 4),
                    Wrap(spacing: 4, runSpacing: 4, children: [
                      for (final r in asJsonList(s['roles'])) StatusChip(label: str(r['name']), tone: Tone.neutral, dense: true),
                      for (final d in asJsonList(s['departments'])) StatusChip(label: str(d['name']), tone: Tone.info, dense: true),
                      if (asJsonList(s['departments']).isEmpty && !boolOf(s['is_admin'])) Text('All departments', style: small),
                    ]),
                    Text('${tr('Last sign-in')} ${s['last_login_at'] != null ? whenLabel(s['last_login_at']) : tr('never')}', style: small),
                    if (str(s['id']) != me)
                      Wrap(spacing: 2, children: [
                        if (ws.canIn('staff.edit') || ws.canIn('staff.assign_roles'))
                          IconButton(tooltip: trn('Edit ${str(s['name'])}'), onPressed: () => _edit(s), icon: const Icon(Icons.edit_outlined)),
                        if (ws.canIn('staff.invite') && (strOrNull(s['phone']) != null || strOrNull(s['email']) != null))
                          IconButton(tooltip: trn('Send sign-in details'), onPressed: busy.isNotEmpty ? null : () => _invite(s), icon: const Icon(Icons.send_outlined)),
                        if (ws.canIn('audit.revoke_sessions'))
                          IconButton(
                            tooltip: trn('Sign out of every device'),
                            onPressed: busy.isNotEmpty
                                ? null
                                : () async {
                                    if (await confirm(context, title: 'Sign ${str(s['name'])} out of every device?', message: 'They sign in again with their details.', confirmLabel: 'Sign out')) {
                                      await run('o:${s['id']}', () => api.post('/vendor/staff/${_id(s)}/sign-out'), success: 'Signed out everywhere.');
                                    }
                                  },
                            icon: const Icon(Icons.logout),
                          ),
                        if (ws.canIn('staff.edit') || ws.canIn('staff.reset_passwords'))
                          IconButton(tooltip: trn('New password'), onPressed: busy.isNotEmpty ? null : () => _newPassword(s), icon: const Icon(Icons.key_outlined)),
                        if (ws.canIn('staff.deactivate'))
                          IconButton(
                            tooltip: trn(boolOf(s['is_active'], true) ? 'Deactivate' : 'Reactivate'),
                            onPressed: busy.isNotEmpty
                                ? null
                                : () => run('a:${s['id']}', () => api.patch('/vendor/staff/${_id(s)}/status', data: {'is_active': !boolOf(s['is_active'], true)}),
                                    success: boolOf(s['is_active'], true) ? 'Deactivated.' : 'Reactivated.'),
                            icon: const Icon(Icons.power_settings_new),
                          ),
                        if (ws.canIn('staff.delete'))
                          IconButton(
                            tooltip: trn('Remove ${str(s['name'])}'),
                            color: toneColors(context, Tone.danger).foreground,
                            onPressed: busy.isNotEmpty
                                ? null
                                : () async {
                                    if (await confirm(context, title: 'Remove ${str(s['name'])} from your team?', message: 'They are signed out at once.', confirmLabel: 'Remove', destructive: true)) {
                                      await run('d:${s['id']}', () => api.delete('/vendor/staff/${_id(s)}'), success: 'Removed.');
                                    }
                                  },
                            icon: const Icon(Icons.delete_outline),
                          ),
                      ]),
                  ]),
                ),
              ),
            ),
          const SizedBox(height: 70),
        ];
      }),
    );
  }
}

class _StaffForm extends ConsumerStatefulWidget {
  const _StaffForm({required this.member, required this.roles});
  final Json? member;
  final List<Json> roles;

  @override
  ConsumerState<_StaffForm> createState() => _StaffFormState();
}

class _StaffFormState extends ConsumerState<_StaffForm> {
  Json get m => widget.member ?? const {};
  late final name = TextEditingController(text: str(m['name']));
  late final jobTitle = TextEditingController(text: str(m['job_title']));
  late final phone = TextEditingController(text: () {
    final p = str(m['phone']);
    return p.startsWith('+250') && p.length > 4 ? '0${p.substring(4)}' : p;
  }());
  late final email = TextEditingController(text: str(m['email']));
  late final username = TextEditingController(text: str(m['username']));
  final password = TextEditingController();
  late final roleIds = stringList(m['role_ids']).toSet();
  late final departmentIds = stringList(m['department_ids']).toSet();
  late bool isAdmin = boolOf(m['is_admin']);
  bool busy = false;
  bool more = false;

  bool get isNew => widget.member == null;
  KitchenWorkspace get ws => ref.read(workspaceProvider).value ?? const KitchenWorkspace();

  @override
  void dispose() {
    for (final c in [name, jobTitle, phone, email, username, password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => busy = true);
    final api = ref.read(apiClientProvider);
    final body = <String, dynamic>{
      'name': name.text.trim(),
      'phone': phone.text.trim().isEmpty ? null : phone.text.trim(),
      'email': email.text.trim().isEmpty ? null : email.text.trim(),
      'username': username.text.trim().isEmpty ? null : username.text.trim(),
      'job_title': jobTitle.text.trim(),
      'department_ids': departmentIds.toList(),
      if (password.text.isNotEmpty) 'password': password.text,
      if (ws.canIn('staff.assign_roles')) 'role_ids': roleIds.toList(),
      if (ws.isAdmin) 'is_admin': isAdmin,
    };
    try {
      final saved = asJson(isNew ? await api.post('/vendor/staff', data: body) : await api.patch('/vendor/staff/${Uri.encodeComponent(str(m['id']))}', data: body));
      if (mounted) Navigator.pop(context, saved.isEmpty ? <String, dynamic>{'name': name.text.trim()} : saved);
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final departments = ws.departments;
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? 'Add employee' : 'Edit ${str(m['name'])}')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: name, autofocus: isNew, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Full name'))),
        const SizedBox(height: 12),
        AppCard(
          color: toneColors(context, Tone.brand).background,
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Sign-in details you give them', style: TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: username,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.none,
                  onChanged: (v) {
                    final clean = v.toLowerCase().replaceAll(RegExp(r'\s+'), '.');
                    if (clean != v) username.value = TextEditingValue(text: clean, selection: TextSelection.collapsed(offset: clean.length));
                    setState(() {});
                  },
                  decoration: InputDecoration(labelText: trn('Username'), hintText: 'aline.barista'),
                ),
              ),
              if (username.text.isEmpty && name.text.trim().length > 1) ...[
                const SizedBox(width: 6),
                TextButton(onPressed: () => setState(() => username.text = suggestUsername(name.text)), child: const Text('Suggest')),
              ],
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: password,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: trn(isNew ? 'Password' : 'New password (optional)'),
                hintText: trn('8 characters or more'),
                helperText: trn(isNew ? 'Leave empty and we make one you can copy.' : boolOf(m['has_password']) ? 'Leave empty to keep the current one.' : 'Leave empty and we make one.'),
              ),
            ),
          ]),
        ),
        TextButton(onPressed: () => setState(() => more = !more), child: Text(more ? 'Fewer details' : 'More details (optional)')),
        if (more) ...[
          TextField(controller: jobTitle, decoration: InputDecoration(labelText: trn('Job title (optional)'), hintText: trn('Head barista'))),
          const SizedBox(height: 8),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: trn('Phone (optional)'), hintText: '078…')),
          const SizedBox(height: 8),
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: trn('Email (optional)'))),
        ],
        if (ws.canIn('staff.assign_roles') && widget.roles.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Roles', style: TextStyle(fontWeight: FontWeight.w900)),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final r in widget.roles)
              FilterChip(label: Text(str(r['name'])), selected: roleIds.contains(str(r['id'])), onSelected: (on) => setState(() => on ? roleIds.add(str(r['id'])) : roleIds.remove(str(r['id'])))),
          ]),
        ],
        if (departments.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Departments', style: TextStyle(fontWeight: FontWeight.w900)),
          Text('Their department permissions only cover these. Leave empty for the whole kitchen.', style: Theme.of(context).textTheme.bodySmall),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in departments)
              FilterChip(label: Text(str(d['name'])), selected: departmentIds.contains(str(d['id'])), onSelected: (on) => setState(() => on ? departmentIds.add(str(d['id'])) : departmentIds.remove(str(d['id'])))),
          ]),
        ],
        if (ws.isAdmin) ...[
          const SizedBox(height: 12),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: isAdmin,
            onChanged: (v) => setState(() => isAdmin = v ?? false),
            title: const Text('Kitchen administrator'),
            subtitle: const Text('Full control of the kitchen, including staff, money and settings.'),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(onPressed: busy || name.text.trim().isEmpty ? null : _save, child: Text(isNew ? 'Add employee' : 'Save')),
      ]),
    );
  }
}

/// Shown once after making an account or a new password: only the hash is kept.
class _CredentialsSheet extends StatelessWidget {
  const _CredentialsSheet({required this.name, required this.credentials});
  final String name;
  final Json credentials;

  @override
  Widget build(BuildContext context) {
    final text = 'KitchenLink sign-in for $name\nSign in as a kitchen team member\nUsername: ${str(credentials['username'])}\nPassword: ${str(credentials['password'])}';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Sign-in details for $name', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text('Give these to $name. For safety this password is shown only now; you can always make a new one.'),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SelectableText('${tr('Username')}: ${str(credentials['username'])}', style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700)),
              SelectableText('${tr('Password')}: ${str(credentials['password'])}', style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700)),
            ]),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: text));
                  if (context.mounted) showSuccess(context, 'Copied.');
                },
                icon: const Icon(Icons.copy),
                label: const Text('Copy details'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))),
          ]),
        ]),
      ),
    );
  }
}

class _RolesTab extends ConsumerStatefulWidget {
  const _RolesTab();

  @override
  ConsumerState<_RolesTab> createState() => _RolesTabState();
}

class _RolesTabState extends ConsumerState<_RolesTab> with OpsPage {
  @override
  Future<Object?> fetch() => api.get('/vendor/roles');

  Future<void> _edit(Json? role) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _RoleForm(role: role, catalogue: asJson(data?['catalogue']))));
    if (saved == true) {
      await load(silent: true);
      if (mounted) showSuccess(context, 'Saved.');
    }
  }

  Future<void> _templates(List<Json> available) async {
    final key = await pickOne<String>(context, 'Add a role from a template', {for (final t in available) str(t['key']): '${str(t['name'])} — ${str(t['description'])}'});
    if (key != null) await run(key, () => api.post('/vendor/roles/from-template', data: {'template_key': key}), success: 'Role added.');
  }

  @override
  Widget build(BuildContext context) {
    return body((json) {
      final roles = asJsonList(json['roles']);
      final available = asJsonList(asJson(json['catalogue'])['role_templates']).where((t) => !roles.any((r) => r['template_key'] == t['key'] || r['name'] == t['name'])).toList();
      final small = Theme.of(context).textTheme.bodySmall;
      return [
        if (ws.isAdmin)
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: [
            if (available.isNotEmpty) OutlinedButton.icon(onPressed: () => _templates(available), icon: const Icon(Icons.copy, size: 18), label: const Text('Add from a template')),
            FilledButton.icon(onPressed: () => _edit(null), icon: const Icon(Icons.add), label: const Text('Create new role')),
          ]),
        const SizedBox(height: 10),
        if (roles.isEmpty) const EmptyState(icon: Icons.key_outlined, title: 'No roles yet'),
        for (final r in roles)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const Icon(Icons.key_outlined, size: 18),
                  const SizedBox(width: 6),
                  Expanded(child: Text(str(r['name']), style: const TextStyle(fontWeight: FontWeight.w900))),
                  StatusChip(label: '${intOf(r['staff_count'])} ${intOf(r['staff_count']) == 1 ? tr('person') : tr('people')}', tone: Tone.neutral, dense: true),
                ]),
                if (strOrNull(r['description']) != null) Text(str(r['description']), style: small),
                Text(
                  '${stringList(r['permissions']).length} ${tr(stringList(r['permissions']).length == 1 ? 'permission' : 'permissions')}${stringList(r['department_ids']).isNotEmpty ? ' · ${stringList(r['department_ids']).length} ${tr('departments only')}' : ''}',
                  style: small,
                ),
                if (ws.isAdmin)
                  Row(children: [
                    Expanded(child: OutlinedButton.icon(onPressed: () => _edit(r), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Edit'))),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: trn('Delete ${str(r['name'])}'),
                      color: toneColors(context, Tone.danger).foreground,
                      onPressed: busy.isNotEmpty
                          ? null
                          : () async {
                              if (await confirm(context, title: 'Delete the role ${str(r['name'])}?', message: 'People with it lose what it allowed.', confirmLabel: 'Delete', destructive: true)) {
                                await run(str(r['id']), () => api.delete('/vendor/roles/${Uri.encodeComponent(str(r['id']))}'), success: 'Role deleted.');
                              }
                            },
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ]),
              ]),
            ),
          ),
      ];
    });
  }
}

class _RoleForm extends ConsumerStatefulWidget {
  const _RoleForm({required this.role, required this.catalogue});
  final Json? role;
  final Json catalogue;

  @override
  ConsumerState<_RoleForm> createState() => _RoleFormState();
}

class _RoleFormState extends ConsumerState<_RoleForm> {
  late final name = TextEditingController(text: str(widget.role?['name']));
  late final description = TextEditingController(text: str(widget.role?['description']));
  late final permissions = stringList(widget.role?['permissions']).toSet();
  late final departmentIds = stringList(widget.role?['department_ids']).toSet();
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => busy = true);
    final api = ref.read(apiClientProvider);
    final body = {'name': name.text.trim(), 'description': description.text.trim(), 'permissions': permissions.toList(), 'department_ids': departmentIds.toList()};
    try {
      if (widget.role != null) {
        await api.patch('/vendor/roles/${Uri.encodeComponent(str(widget.role!['id']))}', data: body);
      } else {
        await api.post('/vendor/roles', data: body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    final groups = asJsonList(widget.catalogue['groups']);
    final small = Theme.of(context).textTheme.bodySmall;
    return Scaffold(
      appBar: AppBar(title: Text(widget.role != null ? 'Edit role: ${str(widget.role!['name'])}' : 'Create new role')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: name, autofocus: widget.role == null, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Role name'), hintText: trn('Pastry chef'))),
        const SizedBox(height: 8),
        TextField(controller: description, decoration: InputDecoration(labelText: trn('Description'))),
        if (ws.departments.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Only for these departments (optional)', style: TextStyle(fontWeight: FontWeight.w900)),
          Text("Leave empty to use each employee's own departments, or the whole kitchen.", style: small),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in ws.departments)
              FilterChip(label: Text(str(d['name'])), selected: departmentIds.contains(str(d['id'])), onSelected: (on) => setState(() => on ? departmentIds.add(str(d['id'])) : departmentIds.remove(str(d['id'])))),
          ]),
        ],
        const SizedBox(height: 12),
        for (final g in groups)
          Builder(builder: (context) {
            final perms = asJsonList(g['permissions']);
            final assignable = perms.where((p) => !boolOf(p['admin_only'])).map((p) => str(p['key'])).toList();
            final all = assignable.isNotEmpty && assignable.every(permissions.contains);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ExpansionTile(
                title: Text(str(g['label']), style: const TextStyle(fontWeight: FontWeight.w900)),
                subtitle: Text('${perms.where((p) => permissions.contains(str(p['key']))).length} / ${assignable.length}', style: small),
                leading: Checkbox(
                  value: all,
                  onChanged: assignable.isEmpty ? null : (on) => setState(() => on == true ? permissions.addAll(assignable) : permissions.removeAll(assignable)),
                ),
                children: [
                  for (final p in perms)
                    CheckboxListTile(
                      dense: true,
                      value: boolOf(p['admin_only']) || permissions.contains(str(p['key'])),
                      onChanged: boolOf(p['admin_only']) ? null : (on) => setState(() => on == true ? permissions.add(str(p['key'])) : permissions.remove(str(p['key']))),
                      title: Text(str(p['label'])),
                      subtitle: boolOf(p['admin_only'])
                          ? const Text('administrators only')
                          : boolOf(p['scoped'])
                              ? const Text('per department')
                              : null,
                    ),
                ],
              ),
            );
          }),
        Text(
          'Items marked "administrators only" (creating roles, giving permissions and roles, choosing managers and administrators, the wallet) stay with kitchen administrators. Changes apply to everyone with this role at once.',
          style: small,
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: busy || name.text.trim().isEmpty ? null : _save, child: Text(widget.role != null ? 'Save role' : 'Create role')),
      ]),
    );
  }
}

/// "Manage employee schedules": who works when (`/vendor/shifts`).
class _ShiftsTab extends ConsumerStatefulWidget {
  const _ShiftsTab();

  @override
  ConsumerState<_ShiftsTab> createState() => _ShiftsTabState();
}

class _ShiftsTabState extends ConsumerState<_ShiftsTab> with OpsPage {
  List<Json> staff = const [];

  @override
  Future<Object?> fetch() async {
    try {
      staff = asJsonList(asJson(await api.get('/vendor/staff', query: {'status': 'active'}))['staff']);
    } catch (_) {
      // Only needed for the form.
    }
    return api.get('/vendor/shifts');
  }

  Future<void> _add() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ShiftForm(staff: staff, departments: ws.departments),
    );
    if (saved == true) {
      await load(silent: true);
      if (mounted) showSuccess(context, 'Shift saved.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: staff.isEmpty ? null : _add, icon: const Icon(Icons.add), label: const Text('Add shift')),
      body: body((json) {
        final rows = asJsonList(json['shifts']);
        if (rows.isEmpty) return [const EmptyState(icon: Icons.calendar_month_outlined, title: 'No shifts planned for the next two weeks')];
        final byDay = <String, List<Json>>{};
        for (final sh in rows) {
          final at = dateOrNull(sh['starts_at']);
          byDay.putIfAbsent(at == null ? '' : rwandaDay(at), () => []).add(sh);
        }
        return [
          for (final day in byDay.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(day.key.toUpperCase(), style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w900)),
                  for (final sh in day.value)
                    Row(children: [
                      SizedBox(
                        width: 104,
                        child: Text(
                          '${dateOrNull(sh['starts_at']) == null ? '' : rwandaClock(dateOrNull(sh['starts_at'])!)}–${dateOrNull(sh['ends_at']) == null ? '' : rwandaClock(dateOrNull(sh['ends_at'])!)}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Expanded(
                        child: Text([str(sh['staff_name']), str(sh['department_name']), str(sh['note'])].where((s) => s.isNotEmpty).join(' · ')),
                      ),
                      IconButton(
                        tooltip: trn('Remove shift'),
                        color: toneColors(context, Tone.danger).foreground,
                        onPressed: busy.isNotEmpty ? null : () => run(str(sh['id']), () => api.delete('/vendor/shifts/${Uri.encodeComponent(str(sh['id']))}'), success: 'Shift removed.'),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ]),
                ]),
              ),
            ),
          const SizedBox(height: 70),
        ];
      }),
    );
  }
}

class _ShiftForm extends ConsumerStatefulWidget {
  const _ShiftForm({required this.staff, required this.departments});
  final List<Json> staff;
  final List<Json> departments;

  @override
  ConsumerState<_ShiftForm> createState() => _ShiftFormState();
}

class _ShiftFormState extends ConsumerState<_ShiftForm> {
  late String staffId = str(widget.staff.first['id']);
  late DateTime startsAt = () {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, now.hour);
  }();
  late DateTime endsAt = startsAt.add(const Duration(hours: 8));
  String departmentId = '';
  final note = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      await ref.read(apiClientProvider).post('/vendor/shifts', data: {
        'staff_id': staffId,
        'starts_at': startsAt.toUtc().toIso8601String(),
        'ends_at': endsAt.toUtc().toIso8601String(),
        'department_id': departmentId.isEmpty ? null : departmentId,
        'note': note.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Add a shift', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          selectField<String>('Employee', staffId, {for (final s in widget.staff) str(s['id']): str(s['name'])}, (v) => setState(() => staffId = v ?? staffId)),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.play_arrow_outlined),
            label: Text('${tr('Starts')}: ${rwandaDay(startsAt)} · ${rwandaClock(startsAt)}'),
            onPressed: () async {
              final p = await pickRwandaDateTime(context, startsAt);
              if (p != null) {
                setState(() {
                  startsAt = p;
                  if (!endsAt.isAfter(p)) endsAt = p.add(const Duration(hours: 8));
                });
              }
            },
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            icon: const Icon(Icons.stop_outlined),
            label: Text('${tr('Ends')}: ${rwandaDay(endsAt)} · ${rwandaClock(endsAt)}'),
            onPressed: () async {
              final p = await pickRwandaDateTime(context, endsAt);
              if (p != null) setState(() => endsAt = p);
            },
          ),
          if (widget.departments.isNotEmpty) ...[
            const SizedBox(height: 10),
            selectField<String>('Department (optional)', departmentId, {'': 'Any', for (final d in widget.departments) str(d['id']): str(d['name'])}, (v) => setState(() => departmentId = v ?? '')),
          ],
          const SizedBox(height: 10),
          TextField(controller: note, decoration: InputDecoration(labelText: trn('Note'))),
          const SizedBox(height: 14),
          FilledButton(onPressed: busy ? null : _save, child: const Text('Save shift')),
        ]),
      );
}
