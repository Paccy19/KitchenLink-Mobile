import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../state/admin_session.dart';
import '../../ui/format.dart';
import '../../ui/query.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// Kitchen modules for the whole platform: how many kitchens use each one,
/// turning one off everywhere, and restricting or allowing it for one
/// kitchen. The website's AdminModulesPage.
class ModulesPage extends StatefulWidget {
  const ModulesPage({super.key});

  @override
  State<ModulesPage> createState() => _ModulesPageState();
}

class _ModulesPageState extends State<ModulesPage> {
  late final session = context.read<AdminSession>();
  late final query = Query<Json>(() async => jmap(await session.api.modulesOverview()), client: session.client);
  List<Json> _vendors = [];
  String _search = '';
  String? _vendorId;
  Json? _vendor;
  Object? error;

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> _find(String text) async {
    setState(() => _search = text.trim());
    if (_search.length < 2) return;
    try {
      final data = jmap(await session.api.listVendors({'search': _search, 'limit': 10}));
      if (mounted) setState(() => _vendors = jlist(data['items'] ?? data['vendors']));
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  Future<void> _open(String id) async {
    setState(() {
      _vendorId = id;
      _vendor = null;
    });
    try {
      final data = jmap(await session.api.modulesForVendor(id));
      if (mounted) setState(() => _vendor = data);
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  Future<void> _platform(Json m) async {
    final available = m['available'] == true;
    if (available && !await confirmDialog(context, 'Turn ${jstr(m['label'])} off for every kitchen? Their records stay.', confirm: 'Turn off everywhere', danger: true)) return;
    try {
      await session.api.setModuleAvailable(jstr(m['key']), !available);
      await query.load();
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  Future<void> _forVendor(String key, bool allowed) async {
    try {
      final data = jmap(await session.api.setModuleForVendor(_vendorId!, key, allowed));
      if (mounted) setState(() => _vendor = data['modules'] == null ? _vendor : data);
      if (data['modules'] == null) await _open(_vendorId!);
      await query.load();
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canWrite = session.can('vendors:write');
    final p = Palette.of(context);
    return PageBody(onRefresh: query.load, children: [
      const PageHeader(title: 'Kitchen modules', description: "Extra features kitchens can add. Turning one off never deletes a kitchen's records."),
      if (error != null) ErrorNote(error: error),
      SectionCard(
        title: 'Modules on the platform',
        child: QueryView<Json>(
          query: query,
          builder: (context, data) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${jint(data['kitchens'])} kitchens', style: TextStyle(fontSize: 12, color: p.muted)),
            const SizedBox(height: 8),
            for (final m in jlist(data['modules']))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(jstr(m['label']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text)),
                    if (m['default_on'] == true) const ToneBadge('On by default'),
                    ToneBadge(m['available'] == true ? 'Available' : 'Off for everyone', tone: m['available'] == true ? Tone.green : Tone.red),
                  ]),
                  Text(jstr(m['description']), style: TextStyle(fontSize: 12, color: p.muted)),
                  Text(
                    '${jint(m['kitchens_using'])} kitchen${jint(m['kitchens_using']) == 1 ? '' : 's'} using it · ${jint(m['kitchens_restricted'])} restricted',
                    style: TextStyle(fontSize: 11, color: p.faint),
                  ),
                  if (canWrite) ...[
                    const SizedBox(height: 6),
                    SmallButton(m['available'] == true ? 'Turn off everywhere' : 'Make available', danger: m['available'] == true, primary: m['available'] != true, onPressed: () => _platform(m)),
                  ],
                ]),
              ),
          ]),
        ),
      ),
      SectionCard(
        title: 'One kitchen',
        description: 'Find a kitchen to see its modules, or restrict one for it.',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          WebSearchInput(hint: 'Kitchen name or phone (2+ letters)', onSubmit: _find),
          if (_search.length >= 2) ...[
            const SizedBox(height: 8),
            if (_vendors.isEmpty) Text('No kitchen found.', style: TextStyle(fontSize: 13, color: p.muted)),
            for (final v in _vendors)
              ListTile(
                dense: true,
                selected: _vendorId == jstr(v['id'] ?? v['_id']),
                title: Text(jstr(v['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(jstr(v['phone'] ?? v['phone_number'])),
                onTap: () => _open(jstr(v['id'] ?? v['_id'])),
              ),
          ],
          if (_vendorId != null) ...[
            const SizedBox(height: 12),
            if (_vendor == null)
              const LoadingBlock()
            else ...[
              Text(jstr(jmap(_vendor!['vendor'])['name']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.text)),
              for (final m in jlist(_vendor!['modules']))
                Builder(builder: (context) {
                  final restricted = ((_vendor!['restricted'] as List?) ?? const []).contains(m['key']);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(jstr(m['label']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ToneBadge(m['active'] == true ? 'On' : 'Off', tone: m['active'] == true ? Tone.green : Tone.slate),
                      if (restricted) const ToneBadge('Restricted', tone: Tone.red),
                      if (m['reason'] == 'unavailable_on_platform') const ToneBadge('Off on the platform', tone: Tone.red),
                      if (canWrite) SmallButton(restricted ? 'Allow' : 'Restrict', primary: restricted, onPressed: () => _forVendor(jstr(m['key']), restricted)),
                    ]),
                  );
                }),
              for (final h in jlist(_vendor!['history']).take(10))
                Text('${formatDate(h['at'])} · ${jstr(h['key'])} ${jstr(h['action'])}${jstr(jmap(h['by'])['name']).isNotEmpty ? ' · ${jstr(jmap(h['by'])['name'])}' : ''}',
                    style: TextStyle(fontSize: 11, color: p.faint)),
            ],
          ],
        ]),
      ),
    ]);
  }
}
