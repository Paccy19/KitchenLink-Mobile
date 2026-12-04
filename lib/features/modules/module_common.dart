import '../../i18n/language.dart';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/uploads.dart';

/// Shared bits of the optional kitchen modules (store, programmes, reports):
/// the website's `src/api/moduleApi.js` and its page helpers.

/// A product or programme form: multipart when it carries a photo, JSON
/// otherwise (the website's `withImage`).
Future<Object?> sendWithImage(ApiClient api, String method, String path, Map<String, dynamic> body, PickedUpload? image) async {
  if (image == null) {
    return switch (method) {
      'POST' => api.post(path, data: body),
      'PATCH' => api.patch(path, data: body),
      _ => api.put(path, data: body),
    };
  }
  final form = FormData();
  body.forEach((key, value) {
    if (value == null) return;
    form.fields.add(MapEntry(key, value is Map || value is List ? jsonEncode(value) : '$value'));
  });
  form.files.add(MapEntry('image', await image.toMultipart()));
  return api.multipart(method, path, form);
}

/// GET helper for a FutureProvider.family keyed by a query string.
final moduleGetProvider = FutureProvider.autoDispose.family<Json, String>((ref, pathWithQuery) async {
  final uri = Uri.parse(pathWithQuery);
  return asJson(await ref.read(apiClientProvider).get(uri.path, query: uri.queryParameters.isEmpty ? null : uri.queryParameters));
});

/// "path?key=value" without empty values.
String withQuery(String path, Map<String, Object?> query) {
  final q = {for (final e in query.entries) if (e.value != null && '${e.value}'.isNotEmpty) e.key: '${e.value}'};
  return q.isEmpty ? path : '$path?${Uri(queryParameters: q).query}';
}

/// A row of pill tabs, like the website's page tabs.
class PillTabs extends StatelessWidget {
  const PillTabs({super.key, required this.tabs, required this.selected, required this.onSelect});

  final List<(String, String)> tabs;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          for (final (key, label) in tabs) ...[
            ChoiceChip(label: Text(label), selected: selected == key, onSelected: (_) => onSelect(key)),
            const SizedBox(width: 8),
          ],
        ]),
      );
}

/// A small coloured tag.
Tone toneFor(String? name) => switch (name) {
      'emerald' || 'green' => Tone.success,
      'amber' => Tone.warning,
      'red' => Tone.danger,
      'blue' => Tone.info,
      _ => Tone.neutral,
    };

/// A text field in a dialog: returns the text, or null when cancelled.
Future<String?> askText(BuildContext context, {required String title, String initial = '', String? hint, String okLabel = 'Save'}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(controller: controller, autofocus: true, decoration: InputDecoration(hintText: trn(hint))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: Text(okLabel)),
      ],
    ),
  );
}

int? numOrNull(String text) => int.tryParse(text.trim());
