import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;

import '../api/api_client.dart' show ApiException, Json;
import '../design/tokens.dart';
import '../i18n/kl_text.dart';
import '../i18n/language.dart';
import 'neighbour_api.dart';

/// Shared pieces of the My Neighbour screens. They take their colours from
/// the role's own theme (KLColors by brightness), so the module looks right
/// in the marketplace, the kitchen and the delivery worker screens.

const int kNeighbourMaxLength = 1000;
const int _maxFileBytes = 10 * 1024 * 1024;
const int _maxVideoBytes = 25 * 1024 * 1024;
const _videoExt = ['mp4', 'webm', 'mov'];
const _photoExt = ['jpg', 'jpeg', 'png', 'webp'];

KLColors nbColors(BuildContext context) => KLColors.of(Theme.of(context).brightness);

Json nbMap(Object? value) => value is Map ? value.cast<String, dynamic>() : <String, dynamic>{};
List<Json> nbList(Object? value) => value is List ? value.map(nbMap).toList() : <Json>[];
String nbStr(Object? value) => value == null ? '' : value.toString();
int nbInt(Object? value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;

String nbError(Object error) => error is ApiException ? error.message : 'Something went wrong. Try again.';

void nbSnack(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String nbInitials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).take(2);
  final text = parts.map((p) => p[0].toUpperCase()).join();
  return text.isEmpty ? '?' : text;
}

/// Today: the time; earlier: day and month (the website's timeLabel).
String nbTime(Object? iso) {
  final date = DateTime.tryParse(nbStr(iso))?.toLocal();
  if (date == null) return '';
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  if (date.year == now.year && date.month == now.month && date.day == now.day) return '${two(date.hour)}:${two(date.minute)}';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${date.day} ${months[date.month - 1]}';
}

class NbAvatar extends StatelessWidget {
  const NbAvatar({super.key, required this.name, this.online = false, this.group = false, this.size = 40});

  final String name;
  final bool online;
  final bool group;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: group ? const Color(0xFF8A5332) : c.espresso, shape: BoxShape.circle),
            child: group
                ? Icon(Icons.groups_rounded, size: size * 0.45, color: c.onEspresso)
                : Text(nbInitials(name), style: TextStyle(color: c.onEspresso, fontWeight: FontWeight.w800, fontSize: size * 0.32)),
          ),
          if (online)
            Positioned(
              right: -1,
              bottom: -1,
              child: Semantics(
                label: tr('Online'),
                child: Container(
                  width: size * 0.3,
                  height: size * 0.3,
                  decoration: BoxDecoration(color: c.success, shape: BoxShape.circle, border: Border.all(color: c.surface, width: 2)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Services someone offers, as small tags.
class NbServiceTags extends StatelessWidget {
  const NbServiceTags({super.key, required this.services});
  final List<String> services;

  @override
  Widget build(BuildContext context) {
    if (services.isEmpty) return const SizedBox.shrink();
    final c = nbColors(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final s in services)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.build_rounded, size: 10, color: c.ink),
                const SizedBox(width: 3),
                Text(s, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: c.ink)),
              ]),
            ),
        ],
      ),
    );
  }
}

/// A search box like the website's (icon + field).
class NbSearchField extends StatelessWidget {
  const NbSearchField({super.key, required this.controller, required this.hint, this.onChanged, this.autofocus = false, this.maxLength = 60});
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final int maxLength;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        onChanged: onChanged,
        inputFormatters: [LengthLimitingTextInputFormatter(maxLength)],
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          hintText: tr(hint),
          labelText: null,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
        ),
      );
}

/// A small pill used for filters and tabs.
class NbChip extends StatelessWidget {
  const NbChip({super.key, required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final fg = selected ? c.onPrimary : c.inkSecondary;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? c.primary : c.fill,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 4)],
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A picked photo, video or PDF.
class NbFile {
  const NbFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
  bool get isVideo => _videoExt.contains(name.toLowerCase().split('.').last);
}

/// Picks a photo, short video or (for messages) a PDF and checks its size
/// and type like the website. Returns null (after a message) when it can't be sent.
Future<NbFile?> nbPickFile(BuildContext context, {bool allowPdf = true}) async {
  final allowed = [..._photoExt, ..._videoExt, if (allowPdf) 'pdf'];
  List<PlatformFile> picked;
  try {
    picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: allowed);
  } catch (_) {
    if (context.mounted) nbSnack(context, 'Could not open your files.');
    return null;
  }
  if (picked.isEmpty) return null;
  final file = picked.first;
  final ext = file.name.toLowerCase().split('.').last;
  String? problem;
  if (!allowed.contains(ext)) {
    problem = allowPdf
        ? 'Send a photo (JPG, PNG, WebP), a short video (MP4, WebM, MOV) or a PDF.'
        : 'Add a photo (JPG, PNG, WebP) or a short video (MP4, WebM, MOV).';
  }
  final bytes = problem == null ? await file.readAsBytes() : Uint8List(0);
  final isVideo = _videoExt.contains(ext);
  if (problem == null && isVideo && bytes.length > _maxVideoBytes) problem = 'Videos can be at most 25 MB.';
  if (problem == null && !isVideo && bytes.length > _maxFileBytes) problem = 'Files can be at most 10 MB.';
  if (problem != null) {
    if (context.mounted) nbSnack(context, problem);
    return null;
  }
  return NbFile(file.name, bytes);
}

/// A photo shows in place; a video or PDF is saved to the phone to open.
/// The file needs the sign-in token, so it's fetched through the API.
class NbAttachment extends StatefulWidget {
  const NbAttachment({super.key, required this.api, required this.attachment, this.mine = false});
  final NeighbourApi api;
  final Json attachment;
  final bool mine;

  @override
  State<NbAttachment> createState() => _NbAttachmentState();
}

class _NbAttachmentState extends State<NbAttachment> {
  Uint8List? _bytes;
  bool _failed = false;
  bool _saving = false;

  String get _type => nbStr(widget.attachment['type']);
  String get _url => nbStr(widget.attachment['url']);
  bool get _image => _type.startsWith('image/');
  bool get _video => _type.startsWith('video/');

  @override
  void initState() {
    super.initState();
    if (_image) _load();
  }

  Future<void> _load() async {
    try {
      final (bytes, _) = await widget.api.attachment(_url);
      if (mounted) setState(() => _bytes = bytes);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  String get _name {
    final name = nbStr(widget.attachment['name']);
    if (name.isNotEmpty && name.contains('.')) return name;
    final ext = switch (_type) {
      'video/mp4' => 'mp4',
      'video/webm' => 'webm',
      'video/quicktime' => 'mov',
      'image/png' => 'png',
      'image/webp' => 'webp',
      'image/jpeg' => 'jpg',
      _ => 'pdf',
    };
    return '${name.isEmpty ? 'file' : name}.$ext';
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final (bytes, _) = await widget.api.attachment(_url);
      final saved = await FilePicker.saveFile(fileName: _name, bytes: bytes);
      if (mounted && saved != null) nbSnack(context, 'Saved.');
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _openPhoto() {
    final bytes = _bytes;
    if (bytes == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: Center(child: InteractiveViewer(child: Image.memory(bytes))),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final fg = widget.mine ? c.onEspresso : c.ink;
    if (_image) {
      if (_failed) return Text('This photo could not be opened.', style: TextStyle(fontSize: 12, color: fg));
      final bytes = _bytes;
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: bytes == null
            ? Container(width: 180, height: 120, decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(12)))
            : GestureDetector(
                onTap: _openPhoto,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 240, maxWidth: 260), child: Image.memory(bytes, fit: BoxFit.cover, semanticLabel: tr('Photo'))),
                ),
              ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: _save,
        borderRadius: BorderRadius.circular(10),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(_video ? Icons.play_circle_outline_rounded : Icons.description_outlined, size: 22, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              _video ? 'Video: tap to save' : nbStr(widget.attachment['name']).isEmpty ? 'File' : nbStr(widget.attachment['name']),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg, decoration: TextDecoration.underline, decorationColor: fg),
            ),
          ),
          if (_saving) ...[const SizedBox(width: 6), SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: fg))],
          if (_failed) Text(' (could not open)', style: TextStyle(fontSize: 11, color: fg)),
        ]),
      ),
    );
  }
}

Future<bool> nbConfirm(BuildContext context, String question, {String yes = 'Yes'}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: Text(question),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(yes)),
      ],
    ),
  );
  return answer ?? false;
}

const _reasons = [
  ('spam', 'Spam'),
  ('harassment', 'Harassment or bullying'),
  ('scam', 'Scam or fraud'),
  ('inappropriate', 'Something inappropriate'),
  ('other', 'Something else'),
];

/// Report a person, a message or a post (the website's ReportDialog).
/// Returns true once the report was sent.
Future<bool> showNbReport(
  BuildContext context, {
  required NeighbourApi api,
  required String handle,
  required String name,
  String? conversationId,
  String? messageId,
  String? postId,
  String? vehicleId,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ReportSheet(api: api, handle: handle, name: name, conversationId: conversationId, messageId: messageId, postId: postId, vehicleId: vehicleId),
  );
  return sent ?? false;
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.api, required this.handle, required this.name, this.conversationId, this.messageId, this.postId, this.vehicleId});
  final NeighbourApi api;
  final String handle;
  final String name;
  final String? conversationId;
  final String? messageId;
  final String? postId;

  /// A car listed for rent (car rental).
  final String? vehicleId;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  String _reason = '';
  final _details = TextEditingController();
  bool _block = true;
  bool _busy = false;
  bool _sent = false;
  String _error = '';

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await widget.api.report({
        'handle': widget.handle,
        if (widget.vehicleId != null) 'vehicle_id': widget.vehicleId
        else if (widget.postId != null) 'post_id': widget.postId
        else ...{
          'conversation_id': widget.conversationId,
          if (widget.messageId != null) 'message_id': widget.messageId,
        },
        'reason': _reason,
        if (_details.text.trim().isNotEmpty) 'details': _details.text.trim(),
        'block': _block,
      });
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final title = widget.postId != null
        ? 'Report this post'
        : widget.messageId != null
            ? 'Report this message'
            : 'Report';
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: _sent
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Thank you', style: KLType.title(c.ink)),
                const SizedBox(height: 8),
                Text('Our team will look at your report. They see only what you reported, not your whole conversation.', style: KLType.body(c.inkSecondary)),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Done')),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text.rich(TextSpan(children: [
                  TextSpan(text: tr(title)),
                  if (widget.messageId == null && widget.postId == null) TextSpan(text: ' ${widget.name}'),
                ]), style: KLType.title(c.ink)),
                const SizedBox(height: 12),
                RadioGroup<String>(
                  groupValue: _reason,
                  onChanged: (v) => setState(() => _reason = v ?? ''),
                  child: Column(children: [
                    for (final (key, label) in _reasons)
                      RadioListTile<String>(value: key, title: Text(label), dense: true, contentPadding: EdgeInsets.zero),
                  ]),
                ),
                TextField(
                  controller: _details,
                  maxLines: 2,
                  maxLength: 500,
                  decoration: InputDecoration(hintText: tr('What happened? (optional)')),
                ),
                CheckboxListTile(
                  value: _block,
                  onChanged: (v) => setState(() => _block = v ?? false),
                  title: const Text('Also block this person'),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
                if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error, style: TextStyle(color: c.danger, fontSize: 12, fontWeight: FontWeight.w600))),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: c.danger, foregroundColor: Colors.white),
                  onPressed: _reason.isEmpty || _busy ? null : _send,
                  child: Text(_busy ? 'Sending…' : 'Send report'),
                ),
              ]),
      ),
    );
  }
}

/// Loads [poll] now, again every [pollEvery], and after any change made through
/// the API (a message sent, a group made…), keeping the last good answer.
mixin NbPolling<T extends StatefulWidget> on State<T> {
  NeighbourApi get pollApi;
  Duration get pollEvery;
  Future<void> poll();

  Timer? _timer;
  StreamSubscription<void>? _changes;

  void startPolling() {
    poll();
    _timer = Timer.periodic(pollEvery, (_) => poll());
    _changes = pollApi.client.changes.listen((_) => poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _changes?.cancel();
    super.dispose();
  }
}

