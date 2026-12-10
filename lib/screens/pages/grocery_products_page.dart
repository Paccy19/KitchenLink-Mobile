import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../state/admin_session.dart';
import '../../ui/format.dart';
import '../../ui/query.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

const _statusLabel = {'published': 'In the shop', 'draft': 'Draft', 'archived': 'Hidden'};
const _statusTone = {'published': Tone.green, 'draft': Tone.amber, 'archived': Tone.slate};

/// GROCERIES: every grocery shop's products. Hide one that should not be sold
/// (the shop is told why) or show it again. The website's
/// AdminGroceryProductsPage; the shops themselves are under Vendors.
class GroceryProductsPage extends StatefulWidget {
  const GroceryProductsPage({super.key});

  @override
  State<GroceryProductsPage> createState() => _GroceryProductsPageState();
}

class _GroceryProductsPageState extends State<GroceryProductsPage> {
  late final session = context.read<AdminSession>();
  String search = '';
  String status = '';
  String shopId = '';
  Object? error;
  late final query = Query<Json>(
    () async => jmap(await session.api.groceryProducts({'search': search, 'status': status, 'shop_id': shopId})),
    client: session.client,
  );

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  void apply(VoidCallback change) {
    setState(change);
    query.load();
  }

  Future<void> _set(Json product, String next) async {
    var reason = '';
    if (next == 'archived') {
      final field = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Hide ${jstr(product['name'])}'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Customers stop seeing it. ${jstr(jmap(product['shop'])['name'])} is told why and can fix it.'),
            const SizedBox(height: 8),
            TextField(controller: field, maxLines: 3, decoration: InputDecoration(hintText: trn('Why (the shop sees this)'))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Back')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, field.text.trim().isNotEmpty), child: const Text('Hide it')),
          ],
        ),
      );
      if (ok != true) return;
      reason = field.text.trim();
    }
    try {
      await session.api.setGroceryProductStatus(jstr(product['id']), {'status': next, if (reason.isNotEmpty) 'reason': reason});
      setState(() => error = null);
      await query.load();
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final canWrite = session.can('vendors:write');
    return PageBody(onRefresh: query.load, children: [
      const PageHeader(title: 'Grocery products', description: 'What grocery shops sell. Hide a product that should not be sold; the shop sees your reason.'),
      if (error != null) ErrorNote(error: error),
      SectionCard(
        title: 'Filters',
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
          WebSearchInput(hint: 'Search products…', onSubmit: (v) => apply(() => search = v.trim())),
          ListenableBuilder(
            listenable: query,
            builder: (context, _) => WebSelect<String>(
              value: shopId,
              options: {'': 'All shops', for (final s in jlist(query.data?['shops'])) jstr(s['id']): jstr(s['name'])},
              onChanged: (v) => apply(() => shopId = v),
            ),
          ),
          WebSelect<String>(
            value: status,
            options: const {'': 'Every status', 'published': 'In the shop', 'draft': 'Draft', 'archived': 'Hidden'},
            onChanged: (v) => apply(() => status = v),
          ),
        ])),
      ),
      SectionCard(
        child: QueryView<Json>(
          query: query,
          builder: (context, data) {
            final items = jlist(data['items']);
            if (items.isEmpty) return const EmptyState(icon: Icons.inventory_2_outlined, title: 'No products here');
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(jstr(item['name']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text)),
                      ToneBadge(_statusLabel[jstr(item['status'])] ?? jstr(item['status']), tone: _statusTone[jstr(item['status'])] ?? Tone.slate),
                    ]),
                    Text(
                      '${jstr(jmap(item['shop'])['name'])} · ${formatRwf(item['price_rwf'])} / ${jstr(item['step_label'])} · stock ${jstr(item['stock_label'])} · changed ${formatDate(item['updated_at'])}',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    if (canWrite && item['status'] != 'draft') ...[
                      const SizedBox(height: 6),
                      item['status'] == 'archived'
                          ? SmallButton('Show again', onPressed: () => _set(item, 'published'))
                          : SmallButton('Hide', danger: true, onPressed: () => _set(item, 'archived')),
                    ],
                  ]),
                ),
            ]);
          },
        ),
      ),
    ]);
  }
}
