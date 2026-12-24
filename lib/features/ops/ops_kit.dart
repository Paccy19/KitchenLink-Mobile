import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/feedback.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import '../workspace/workspace.dart';

export '../../core/network/json.dart';
export '../../core/network/api_exception.dart' show errorMessage, ApiException;
export '../../core/providers.dart' show apiClientProvider;
export '../../core/theme/app_theme.dart' show Tone, toneColors;
export '../../core/widgets/components.dart';
export '../../core/widgets/feedback.dart';
export '../workspace/workspace.dart' show workspaceProvider, KitchenWorkspace;

/// The server's rule for each request (`GET /vendor/permissions` → `routes`:
/// `'POST /vendor/...': [permissions]`), loaded once per sign-in.
final vendorRoutesProvider = FutureProvider<Json?>((ref) async {
  ref.watch(apiClientProvider);
  try {
    final routes = asJson(asJson(await ref.read(apiClientProvider).get('/vendor/permissions'))['routes']);
    return routes.isEmpty ? null : routes;
  } catch (_) {
    return null;
  }
});

/// The website's `canRoute(workspace, routes, key, departmentId)`.
bool canRoute(KitchenWorkspace ws, Json? routes, String key, [String? departmentId]) {
  if (ws.isAdmin) return true;
  if (routes == null) return true;
  final list = routes[key];
  if (list is! List) return false;
  if (list.contains('admin')) return false;
  if (list.isEmpty) return true;
  return list.any((p) => ws.canIn('$p', departmentId));
}

/// Shared pieces for the kitchen's operations pages ported from the website
/// (`src/components/vendor-dashboard/ops/ui.jsx`): a page that loads one GET
/// and refreshes it every few seconds (`useLoad`), buttons that run one write
/// at a time and show the server's message (`useAction`), and small widgets.
mixin OpsPage<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  Json? data;
  Object? loadError;
  bool loading = true;

  /// The key of the write running now ('' when none), like `action.busy`.
  String busy = '';
  Timer? _timer;

  ApiClient get api => ref.read(apiClientProvider);
  KitchenWorkspace get ws => ref.read(workspaceProvider).value ?? const KitchenWorkspace();

  /// May this person make [route] (e.g. `'POST /vendor/service/orders/:order_id/collect'`)?
  bool allowed(String route, [String? departmentId]) => canRoute(ws, ref.read(vendorRoutesProvider).value, route, departmentId);

  /// What the page shows: one GET.
  Future<Object?> fetch();

  /// Refresh while open (null: only on pull or after a write).
  Duration? get every => null;

  @override
  void initState() {
    super.initState();
    load();
    ref.read(vendorRoutesProvider.future).then((_) {
      if (mounted) setState(() {});
    });
    final interval = every;
    if (interval != null) _timer = Timer.periodic(interval, (_) => load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// A failed background refresh keeps what is on screen.
  Future<void> load({bool silent = false}) async {
    if (!silent && data == null) setState(() => loading = true);
    try {
      final result = asJson(await fetch());
      if (!mounted) return;
      setState(() {
        data = result;
        loadError = null;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (!silent || data == null) loadError = e;
        loading = false;
      });
    }
  }

  /// Runs one write, shows [success] (or the server's error), then reloads.
  Future<T?> run<T>(String key, Future<T> Function() action, {String? success, bool reload = true}) async {
    if (busy.isNotEmpty) return null;
    setState(() => busy = key);
    try {
      final result = await action();
      if (mounted && success != null) showSuccess(context, success);
      if (reload) await load(silent: true);
      return result;
    } catch (e) {
      if (mounted) await reportFailure(context, e);
      return null;
    } finally {
      if (mounted) setState(() => busy = '');
    }
  }

  /// The page body: loading, error with "Try again", or [builder].
  Widget body(List<Widget> Function(Json data) builder, {List<Widget> header = const []}) {
    final children = <Widget>[...header];
    if (loading && data == null) {
      children.add(const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())));
    } else if (data == null) {
      children.add(ErrorState(error: loadError ?? 'Could not load this page.', onRetry: load));
    } else {
      children.addAll(builder(data!));
    }
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: children),
    );
  }
}

/// A short text answer (the website's `window.prompt`). Null when cancelled.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String? message,
  String hint = '',
  String initial = '',
  bool required = false,
  String confirmLabel = 'OK',
  int maxLength = 300,
  TextInputType? keyboard,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (message != null) ...[Text(message), const SizedBox(height: 10)],
          TextField(
            controller: controller,
            autofocus: true,
            maxLength: maxLength,
            keyboardType: keyboard,
            minLines: 1,
            maxLines: keyboard == TextInputType.number ? 1 : 3,
            decoration: InputDecoration(hintText: trn(hint)),
            onChanged: (_) => setState(() {}),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: required && controller.text.trim().isEmpty ? null : () => Navigator.pop(context, controller.text.trim()),
            child: Text(confirmLabel),
          ),
        ],
      ),
    ),
  );
}

/// Picks one of [options] (value → label) in a bottom sheet. Null when dismissed.
Future<T?> pickOne<T>(BuildContext context, String title, Map<T, String> options) => showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          for (final e in options.entries) ListTile(title: Text(e.value), onTap: () => Navigator.pop(context, e.key)),
        ]),
      ),
    );

/// The website's `DepartmentTabs`: All, then each department (and "No department").
class DepartmentChips extends StatelessWidget {
  const DepartmentChips({super.key, required this.departments, required this.value, required this.onChanged, this.includeNone = false});

  final List<Json> departments;
  final String value;
  final ValueChanged<String> onChanged;
  final bool includeNone;

  @override
  Widget build(BuildContext context) {
    if (departments.isEmpty) return const SizedBox.shrink();
    final options = {'': 'All', for (final d in departments) str(d['id']): str(d['name']), if (includeNone) 'none': 'No department'};
    return SizedBox(
      height: 40,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        for (final e in options.entries)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(label: Text(e.value), selected: value == e.key, onSelected: (_) => onChanged(e.key)),
          ),
      ]),
    );
  }
}

/// Two or more views of one page (the website's segmented buttons).
class Segments<T> extends StatelessWidget {
  const Segments({super.key, required this.value, required this.options, required this.onChanged});

  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<T>(
        showSelectedIcon: false,
        segments: [for (final e in options.entries) ButtonSegment(value: e.key, label: Text(e.value))],
        selected: {value},
        onSelectionChanged: (s) => onChanged(s.first),
      );
}

/// A coloured note (warnings, flags, holds).
class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.tone = Tone.warning, this.icon, this.trailing});

  final String text;
  final Tone tone;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = toneColors(context, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: c.background, borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        if (icon != null) ...[Icon(icon, size: 16, color: c.foreground), const SizedBox(width: 6)],
        Expanded(child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.foreground))),
        ?trailing,
      ]),
    );
  }
}

/// "5 min ago" for a time the server sent (the website's `minutesAgo`).
String minutesAgo(Object? value) {
  final at = dateOrNull(value);
  if (at == null) return '';
  final minutes = DateTime.now().difference(at).inMinutes;
  if (minutes < 1) return 'just now';
  if (minutes < 60) return '$minutes min ago';
  final hours = minutes ~/ 60;
  return hours < 24 ? '${hours}h ${minutes % 60}m ago' : '${hours ~/ 24}d ago';
}

/// "Tue 14:30" for a date the server sent (the website's `when`).
String whenLabel(Object? value) {
  final at = dateOrNull(value)?.toLocal();
  if (at == null) return '';
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  String two(int n) => n.toString().padLeft(2, '0');
  final now = DateTime.now();
  final today = at.year == now.year && at.month == now.month && at.day == now.day;
  return '${today ? 'Today' : days[at.weekday - 1]} ${two(at.hour)}:${two(at.minute)}';
}

/// A stage's colour on the website (`amber`, `blue`, `emerald`…).
Tone toneOf(String name) => switch (name) {
      'amber' || 'yellow' || 'orange' => Tone.warning,
      'blue' || 'sky' || 'violet' => Tone.info,
      'emerald' || 'green' => Tone.success,
      'red' || 'rose' => Tone.danger,
      'brown' => Tone.brand,
      _ => Tone.neutral,
    };

/// Downloads [path] and asks where to save it (the website's `saveBlob`).
Future<void> saveDownload(BuildContext context, ApiClient api, String path, String fileName, {Map<String, dynamic>? query, String? mimeType}) async {
  try {
    final bytes = await api.download(path, query: query);
    final saved = await FilePicker.saveFile(fileName: fileName, bytes: Uint8List.fromList(bytes), mimeType: mimeType ?? 'application/octet-stream');
    if (saved != null && context.mounted) showSuccess(context, 'Saved $fileName.');
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}
