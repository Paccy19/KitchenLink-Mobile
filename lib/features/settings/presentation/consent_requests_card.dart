import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/json.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/components.dart';
import '../../../core/widgets/feedback.dart';
import '../../../i18n/kl_text.dart';
import '../../../i18n/language.dart';

/// `GET /vendor/consent-requests?kind=` → `{pending, history}`.
final consentRequestsProvider = FutureProvider.autoDispose.family<Json, String>(
  (ref, kind) async => asJson(await ref.read(apiClientProvider).get('/vendor/consent-requests', query: {'kind': kind})),
);

String _date(Object? value) {
  final at = dateOrNull(value)?.toUtc().add(const Duration(hours: 2));
  if (at == null) return '';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${at.day} ${months[at.month - 1]} ${at.year}';
}

String _historyLine(Json r) {
  final by = str(asJson(r['responded_by'])['name']);
  final who = by.isEmpty ? tr('your kitchen') : by;
  if (r['origin'] == 'vendor') return '${tr('You stopped taking part')} ($who)';
  final what = r['kind'] == 'vendor_type'
      ? '${str(r['current_label'])} → ${str(r['proposed_label'])}'
      : (r['current_value'] == true ? tr('Confirm taking part') : tr('Invitation to take part'));
  if (r['status'] == 'accepted' || r['status'] == 'rejected') return '$what · ${tr(r['status'] == 'accepted' ? 'accepted' : 'rejected')} ${tr('by')} $who';
  if (r['closed_reason'] == 'outdated') return '$what · ${tr('no longer applied')}';
  if (r['status'] == 'withdrawn') return '$what · ${tr('withdrawn by KitchenLink')}';
  return '$what · ${tr('not answered in time')}';
}

const _statusLook = {
  'accepted': ('Accepted', Tone.success),
  'rejected': ('Rejected', Tone.neutral),
  'withdrawn': ('Withdrawn', Tone.neutral),
  'expired': ('Expired', Tone.neutral),
};

/// Changes KitchenLink proposes to this kitchen (the website's
/// ConsentRequestsCard; [kind] `vendor_type` or `nationwide`): the current
/// setting, the proposed one, the reason, Accept / Reject. Nothing changes
/// until the kitchen accepts. Past answers below. Hidden when there are none,
/// or when this person may not see them.
class ConsentRequestsCard extends ConsumerStatefulWidget {
  const ConsentRequestsCard({super.key, required this.kind, this.intro, this.onAnswered});

  final String kind;
  final String? intro;

  /// After an answer (the setting it changes may need reloading).
  final VoidCallback? onAnswered;

  @override
  ConsumerState<ConsentRequestsCard> createState() => _ConsentRequestsCardState();
}

class _ConsentRequestsCardState extends ConsumerState<ConsentRequestsCard> {
  final _notes = <String, TextEditingController>{};
  bool _busy = false;
  bool _history = false;

  @override
  void dispose() {
    for (final c in _notes.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _answer(Json r, bool accept) async {
    setState(() => _busy = true);
    final id = Uri.encodeComponent(str(r['id']));
    try {
      await ref.read(apiClientProvider).post('/vendor/consent-requests/$id/${accept ? 'accept' : 'reject'}', data: {'note': _notes[str(r['id'])]?.text.trim() ?? ''});
      if (mounted) showSuccess(context, accept ? 'Accepted. The change is now active.' : 'Rejected. Nothing changed.');
      widget.onAnswered?.call();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      ref.invalidate(consentRequestsProvider(widget.kind));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(consentRequestsProvider(widget.kind)).value;
    final pending = asJsonList(value?['pending']);
    final history = asJsonList(value?['history']);
    if (pending.isEmpty && history.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final warn = toneColors(context, Tone.warning);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.help_outline_rounded, size: 16),
            const SizedBox(width: 6),
            Text(tr('Requests from KitchenLink').toUpperCase(), style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w900, letterSpacing: 1)),
          ]),
          if (widget.intro != null && pending.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(widget.intro!)),
          for (final r in pending)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: warn.background, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(
                  r['kind'] == 'vendor_type'
                      ? 'KitchenLink proposes a new kitchen type'
                      : r['current_value'] == true
                          ? 'Please confirm nationwide events'
                          : 'Invitation: nationwide events',
                  style: TextStyle(fontWeight: FontWeight.w900, color: warn.foreground),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  _box(context, 'Now', str(r['current_label'])),
                  Icon(Icons.arrow_forward_rounded, size: 18, color: warn.foreground),
                  _box(context, 'Proposed', str(r['proposed_label'])),
                ]),
                if (strOrNull(r['reason']) != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${tr('Reason')}: “${r['reason']}”', style: TextStyle(fontSize: 12, color: warn.foreground))),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${tr(r['kind'] == 'nationwide' ? 'Taking part is optional. It only starts if you accept, and you can stop at any time.' : 'Your type only changes if you accept.')} '
                    '${tr('Asked by')} ${strOrNull(asJson(r['requested_by'])['name']) ?? 'KitchenLink'} ${tr('on')} ${_date(r['created_at'])}'
                    '${r['expires_at'] != null ? ', ${tr('answer by')} ${_date(r['expires_at'])}' : ''}.',
                    style: TextStyle(fontSize: 12, color: warn.foreground),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _notes.putIfAbsent(str(r['id']), TextEditingController.new),
                  maxLength: 300,
                  decoration: InputDecoration(hintText: trn('A note for KitchenLink (optional)'), counterText: ''),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  FilledButton.icon(onPressed: _busy ? null : () => _answer(r, true), icon: const Icon(Icons.check, size: 18), label: const Text('Accept')),
                  OutlinedButton.icon(onPressed: _busy ? null : () => _answer(r, false), icon: const Icon(Icons.close, size: 18), label: const Text('Reject')),
                ]),
              ]),
            ),
          if (history.isNotEmpty) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: () => setState(() => _history = !_history), child: Text(_history ? 'Hide past requests' : '${tr('Past requests')} (${history.length})')),
            ),
            if (_history)
              for (final r in history)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_historyLine(r), style: const TextStyle(fontSize: 12.5)),
                        if (strOrNull(r['response_note']) != null) Text('“${r['response_note']}”', style: theme.textTheme.bodySmall),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      StatusChip(label: (_statusLook[str(r['status'])] ?? _statusLook['expired']!).$1, tone: (_statusLook[str(r['status'])] ?? _statusLook['expired']!).$2, dense: true),
                      Text(_date(r['responded_at'] ?? r['created_at']), style: theme.textTheme.labelSmall),
                    ]),
                  ]),
                ),
          ],
        ]),
      ),
    );
  }

  Widget _box(BuildContext context, String label, String value) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(label).toUpperCase(), style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 10, fontWeight: FontWeight.w800)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w900)),
        ]),
      );
}
