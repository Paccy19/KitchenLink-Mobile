import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import '../api/api_client.dart' show Json;
import '../design/tokens.dart';
import '../i18n/kl_text.dart';
import '../i18n/language.dart';
import 'neighbour_api.dart';
import 'neighbour_screen.dart' show NbPeopleList;
import 'neighbour_ui.dart';

/// One chat on a page of its own (opened from Nearby services). My Neighbour
/// itself shows [NbConversationView] in its body, like the website.
class NbConversationScreen extends StatelessWidget {
  const NbConversationScreen({super.key, required this.api, required this.id});
  final NeighbourApi api;
  final String id;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: nbColors(context).surface,
        body: SafeArea(
          child: NbConversationView(api: api, id: id, onBack: () => Navigator.of(context).pop(), onClosed: () => Navigator.of(context).pop()),
        ),
      );
}

/// One chat, direct or group (the website's Conversation): its header (back
/// on narrow screens, the name, the menu), the messages and the composer. It
/// sits in the body of whatever shows it. Refreshes every 4 s; opening it
/// marks it read on the server.
class NbConversationView extends StatefulWidget {
  const NbConversationView({super.key, required this.api, required this.id, this.onBack, this.onClosed});
  final NeighbourApi api;
  final String id;

  /// Shows the back arrow (narrow screens); wide screens keep the list beside the chat.
  final VoidCallback? onBack;

  /// After leaving the group: the chat is gone.
  final VoidCallback? onClosed;

  @override
  State<NbConversationView> createState() => _NbConversationViewState();
}

class _NbConversationViewState extends State<NbConversationView> with NbPolling<NbConversationView> {
  final _draft = TextEditingController();
  Json? _conversation;
  List<Json> _latest = [];
  List<Json> _older = [];
  bool _hasMoreBefore = false;
  bool _noMoreOlder = false;
  String _loadError = '';
  String _error = '';
  NbFile? _file;
  bool _sending = false;
  DateTime _lastTyping = DateTime.fromMillisecondsSinceEpoch(0);

  NeighbourApi get api => widget.api;

  @override
  NeighbourApi get pollApi => widget.api;
  @override
  Duration get pollEvery => const Duration(seconds: 4);

  @override
  void initState() {
    super.initState();
    startPolling();
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Future<void> poll() async {
    try {
      final data = await api.conversation(widget.id, limit: 50);
      if (!mounted) return;
      setState(() {
        _conversation = nbMap(data['conversation']);
        _latest = nbList(data['messages']);
        _hasMoreBefore = data['has_more_before'] == true;
        _loadError = '';
      });
    } catch (e) {
      if (mounted && _conversation == null) setState(() => _loadError = nbError(e));
    }
  }

  List<Json> get _messages {
    final seen = {for (final m in _latest) nbStr(m['id'])};
    return [..._older.where((m) => !seen.contains(nbStr(m['id']))), ..._latest];
  }

  Future<void> _loadOlder() async {
    final all = _messages;
    if (all.isEmpty) return;
    try {
      final data = await api.conversation(widget.id, before: nbStr(all.first['created_at']), limit: 50);
      if (!mounted) return;
      setState(() {
        _older = [...nbList(data['messages']), ..._older];
        if (data['has_more_before'] != true) _noMoreOlder = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    }
  }

  void _onType(String value) {
    setState(() {});
    if (value.isNotEmpty && DateTime.now().difference(_lastTyping) > const Duration(seconds: 3)) {
      _lastTyping = DateTime.now();
      api.typing(widget.id).catchError((_) => <String, dynamic>{});
    }
  }

  Future<void> _send() async {
    final text = _draft.text.trim();
    if ((text.isEmpty && _file == null) || _sending) return;
    setState(() {
      _sending = true;
      _error = '';
    });
    try {
      final file = _file;
      if (file != null) {
        await api.sendFile(widget.id, file.name, file.bytes, body: text);
      } else {
        await api.sendText(widget.id, text);
      }
      if (!mounted) return;
      _draft.clear();
      setState(() => _file = null);
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _act(String kind) async {
    final conversation = _conversation ?? const {};
    final handle = nbStr(nbMap(conversation['with'])['handle']);
    try {
      switch (kind) {
        case 'archive':
          await api.archive(widget.id, conversation['archived'] != true);
        case 'leave':
          if (!await nbConfirm(context, tr('Leave this group?'), yes: 'Leave group')) return;
          await api.leaveGroup(widget.id);
          if (mounted) widget.onClosed?.call();
          return;
        case 'block':
          await api.block(handle);
        case 'unblock':
          await api.unblock(handle);
      }
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    }
  }

  Future<void> _groupInfo() async {
    final left = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => NbGroupInfoScreen(api: api, id: widget.id)));
    if (left == true && mounted) widget.onClosed?.call();
  }

  Future<void> _report({String? messageId, String? handle, String? name}) async {
    final conversation = _conversation ?? const {};
    final other = nbMap(conversation['with']);
    final sent = await showNbReport(
      context,
      api: api,
      handle: handle ?? nbStr(other['handle']),
      name: name ?? nbStr(conversation['title']),
      conversationId: widget.id,
      messageId: messageId,
    );
    if (sent) await poll();
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final conversation = _conversation;
    if (conversation == null) {
      return Center(
        child: _loadError.isEmpty
            ? const CircularProgressIndicator()
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_loadError, textAlign: TextAlign.center, style: TextStyle(color: c.danger)),
                  if (widget.onBack != null) TextButton(onPressed: widget.onBack, child: const Text('Back')),
                ]),
              ),
      );
    }
    final isGroup = nbStr(conversation['category']) == 'group';
    final other = nbMap(conversation['with']);
    final group = nbMap(conversation['group']);
    final typing = conversation['typing'] == true;
    final typingNames = (conversation['typing_names'] is List ? conversation['typing_names'] as List : const []).join(', ');
    final subtitle = isGroup
        ? (typing ? '$typingNames ${tr('typing…')}' : '${nbInt(group['member_count'])} ${tr(nbInt(group['member_count']) == 1 ? 'person' : 'people')} · ${tr('Tap for group info')}')
        : typing
            ? tr('Typing…')
            : other['online'] == true
                ? tr('Online')
                : nbStr(other['username']).isNotEmpty
                    ? '@${nbStr(other['username'])}'
                    : '';
    final messages = _messages.reversed.toList();
    final showOlder = !_noMoreOlder && (_older.isNotEmpty || _hasMoreBefore);
    final canSend = conversation['can_send'] != false;
    final menu = PopupMenuButton<String>(
      tooltip: tr('More options'),
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (value) => switch (value) {
        'info' => _groupInfo(),
        'report' => _report(),
        _ => _act(value),
      },
      itemBuilder: (_) => [
        if (isGroup) PopupMenuItem(value: 'info', child: _MenuRow(Icons.info_outline_rounded, 'Group info')),
        PopupMenuItem(
          value: 'archive',
          child: conversation['archived'] == true ? _MenuRow(Icons.unarchive_outlined, 'Move back to inbox') : _MenuRow(Icons.archive_outlined, 'Archive'),
        ),
        if (isGroup) PopupMenuItem(value: 'leave', child: _MenuRow(Icons.logout_rounded, 'Leave group', danger: true)),
        if (!isGroup && nbStr(other['handle']).isNotEmpty) ...[
          PopupMenuItem(value: conversation['blocked_by_me'] == true ? 'unblock' : 'block', child: _MenuRow(Icons.block_rounded, conversation['blocked_by_me'] == true ? 'Unblock' : 'Block')),
          PopupMenuItem(value: 'report', child: _MenuRow(Icons.flag_outlined, 'Report', danger: true)),
        ],
      ],
    );
    final who = Row(children: [
      NbAvatar(name: nbStr(conversation['title']), online: other['online'] == true, group: isGroup, size: 40),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(nbStr(conversation['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: c.ink)),
          if (subtitle.isNotEmpty)
            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: typing ? c.success : c.inkSecondary, fontWeight: typing ? FontWeight.w600 : FontWeight.w400)),
        ]),
      ),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // The website's chat header: back (narrow screens), who, the menu.
      Container(
        decoration: BoxDecoration(color: c.surface, border: Border(bottom: BorderSide(color: c.line))),
        padding: EdgeInsets.fromLTRB(widget.onBack != null ? 4 : 14, 8, 4, 8),
        child: Row(children: [
          if (widget.onBack != null) IconButton(tooltip: tr('Back'), onPressed: widget.onBack, icon: const Icon(Icons.arrow_back_rounded)),
          Expanded(child: isGroup ? InkWell(onTap: _groupInfo, borderRadius: BorderRadius.circular(12), child: who) : who),
          menu,
        ]),
      ),
      Expanded(
        child: ColoredBox(
          color: KLChat.background(c),
          child: ListView(
            reverse: true,
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
            children: [
              for (final message in messages) _bubble(context, message, isGroup, other),
              if (messages.isEmpty) Padding(padding: const EdgeInsets.only(top: 24), child: Text('Say hello 👋', textAlign: TextAlign.center, style: KLType.body(c.inkTertiary))),
              Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  constraints: const BoxConstraints(maxWidth: 420),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: c.surface, border: Border.all(color: c.line), borderRadius: BorderRadius.circular(12)),
                  child: Text('Be kind. Never share passwords, payment codes or your PIN.', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: c.inkSecondary)),
                ),
              ),
              if (showOlder) Center(child: TextButton(onPressed: _loadOlder, child: const Text('Load older messages'))),
            ],
          ),
        ),
      ),
      if (canSend) _composer(context) else _cannotSend(context, conversation),
    ]);
  }

  Widget _bubble(BuildContext context, Json message, bool isGroup, Json other) {
    final c = nbColors(context);
    if (message['system'] == true) {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(20)),
          child: Text(nbStr(message['body']), textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: c.inkSecondary)),
        ),
      );
    }
    final mine = message['mine'] == true;
    final author = nbMap(message['author']);
    final attachment = nbMap(message['attachment']);
    final body = nbStr(message['body']);
    final status = nbStr(message['status']);
    final reportHandle = isGroup ? nbStr(author['handle']) : nbStr(other['handle']);
    final fg = mine ? (c.isDark ? c.onPrimary : Colors.white) : c.ink;
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
      decoration: BoxDecoration(
        color: mine ? (c.isDark ? c.primary : null) : c.surface,
        gradient: mine && !c.isDark ? KLChat.mineGradient : null,
        border: mine ? null : Border.all(color: c.line),
        boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 2, offset: Offset(0, 1))],
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(mine ? 16 : 6),
          bottomRight: Radius.circular(mine ? 6 : 16),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (isGroup && !mine && author.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(nbStr(author['display_name']), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF8A5332))),
          ),
        if (attachment.isNotEmpty) NbAttachment(api: api, attachment: attachment, mine: mine),
        if (body.isNotEmpty) Text(body, style: TextStyle(fontSize: 14, height: 1.35, color: fg)),
        const SizedBox(height: 2),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text(nbTime(message['created_at']), style: TextStyle(fontSize: 10, color: fg.withValues(alpha: 0.65))),
          if (mine) ...[
            const SizedBox(width: 4),
            Icon(
              status == 'read' || status == 'delivered' ? Icons.done_all_rounded : Icons.done_rounded,
              size: 14,
              color: status == 'read' ? const Color(0xFF7DD3FC) : fg.withValues(alpha: 0.7),
              semanticLabel: tr(status == 'read' ? 'Read' : status == 'delivered' ? 'Delivered' : 'Sent'),
            ),
          ],
        ]),
      ]),
    );
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: !mine && reportHandle.isNotEmpty
          ? Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Flexible(child: GestureDetector(
                onLongPress: () => _report(messageId: nbStr(message['id']), handle: isGroup ? reportHandle : null, name: nbStr(author['display_name'])),
                child: bubble,
              )),
              IconButton(
                tooltip: tr('Report this message'),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.flag_outlined, size: 14, color: c.inkTertiary.withValues(alpha: 0.6)),
                onPressed: () => _report(messageId: nbStr(message['id']), handle: isGroup ? reportHandle : null, name: nbStr(author['display_name'])),
              ),
            ])
          : bubble,
    );
  }

  Widget _composer(BuildContext context) {
    final c = nbColors(context);
    final canSubmit = (_draft.text.trim().isNotEmpty || _file != null) && !_sending;
    return Container(
      decoration: BoxDecoration(color: c.surface, border: Border(top: BorderSide(color: c.line))),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(_error, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.danger))),
        if (_file != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InputChip(
              avatar: const Icon(Icons.description_outlined, size: 18),
              label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: Text(_file!.name, overflow: TextOverflow.ellipsis)),
              onDeleted: () => setState(() => _file = null),
              deleteButtonTooltipMessage: tr('Remove file'),
            ),
          ),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          IconButton.outlined(
            tooltip: tr('Attach a photo, video or PDF'),
            onPressed: () async {
              final file = await nbPickFile(context);
              if (file != null && mounted) {
                setState(() {
                  _file = file;
                  _error = '';
                });
              }
            },
            icon: const Icon(Icons.attach_file_rounded, size: 20),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: _draft,
              minLines: 1,
              maxLines: 5,
              maxLength: kNeighbourMaxLength,
              onChanged: _onType,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: tr('Write a message…'), counterText: '', isDense: true),
            ),
          ),
          const SizedBox(width: 6),
          Opacity(
            opacity: canSubmit || _sending ? 1 : 0.4,
            child: Material(
              color: c.isDark ? c.primary : null,
              borderRadius: BorderRadius.circular(16),
              child: Ink(
                decoration: BoxDecoration(gradient: c.isDark ? null : KLChat.mineGradient, borderRadius: BorderRadius.circular(16)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: canSubmit ? _send : null,
                  child: Tooltip(
                    message: tr('Send message'),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: _sending
                            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.isDark ? c.onPrimary : Colors.white))
                            : Icon(Icons.send_rounded, size: 18, color: c.isDark ? c.onPrimary : Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _cannotSend(BuildContext context, Json conversation) {
    final c = nbColors(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(color: c.surface, border: Border(top: BorderSide(color: c.line))),
      padding: const EdgeInsets.all(16),
      child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(nbStr(conversation['cannot_send_reason']), textAlign: TextAlign.center, style: KLType.body(c.inkSecondary)),
        if (conversation['blocked_by_me'] == true) TextButton(onPressed: () => _act('unblock'), child: const Text('Unblock')),
      ]),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.icon, this.label, {this.danger = false});
  final IconData icon;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final color = danger ? c.danger : c.ink;
    return Row(children: [Icon(icon, size: 18, color: color), const SizedBox(width: 10), Text(label, style: TextStyle(color: color))]);
  }
}

/// Find people from the top bar; picking one returns that chat to My Neighbour.
class NbFindPeopleScreen extends StatelessWidget {
  const NbFindPeopleScreen({super.key, required this.api});
  final NeighbourApi api;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: nbColors(context).canvas,
        appBar: AppBar(title: const Text('Find people')),
        body: NbPeopleList(
          api: api,
          autofocus: true,
          onOpened: (id) async => Navigator.of(context).pop(id),
        ),
      );
}

/// Choose people (everyone who can be found, or by name) for a group.
class NbPeoplePicker extends StatefulWidget {
  const NbPeoplePicker({super.key, required this.api, required this.chosen, required this.onToggle, this.exclude = const []});
  final NeighbourApi api;
  final List<Json> chosen;
  final ValueChanged<Json> onToggle;
  final List<String> exclude;

  @override
  State<NbPeoplePicker> createState() => _NbPeoplePickerState();
}

class _NbPeoplePickerState extends State<NbPeoplePicker> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Json>? _people;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load(String term) async {
    if (term.replaceFirst(RegExp('^@'), '').length == 1) return;
    final seq = ++_seq;
    try {
      final data = await widget.api.searchPeople(q: term.isEmpty ? null : term);
      if (mounted && seq == _seq) setState(() => _people = nbList(data['people']));
    } catch (_) {
      if (mounted && seq == _seq) setState(() => _people = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final picked = {for (final p in widget.chosen) nbStr(p['handle'])};
    final people = (_people ?? const <Json>[]).where((p) => !widget.exclude.contains(nbStr(p['handle']))).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.chosen.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final p in widget.chosen)
              InputChip(
                label: Text(nbStr(p['display_name'])),
                onDeleted: () => widget.onToggle(p),
                deleteButtonTooltipMessage: tr('Remove'),
              ),
          ]),
        ),
      NbSearchField(
        controller: _q,
        maxLength: 40,
        hint: 'Name or @username',
        onChanged: (value) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 350), () => _load(value.trim()));
        },
      ),
      const SizedBox(height: 6),
      if (_people == null)
        Padding(padding: const EdgeInsets.all(12), child: Text('Searching…', style: KLType.body(c.inkTertiary)))
      else if (people.isEmpty)
        Padding(padding: const EdgeInsets.all(12), child: Text('Nobody found.', style: KLType.body(c.inkSecondary)))
      else
        for (final person in people)
          CheckboxListTile(
            value: picked.contains(nbStr(person['handle'])),
            onChanged: (_) => widget.onToggle(person),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            secondary: NbAvatar(name: nbStr(person['display_name']), online: person['online'] == true, size: 32),
            title: Text(nbStr(person['display_name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: nbStr(person['username']).isEmpty ? null : Text('@${nbStr(person['username'])}'),
          ),
    ]);
  }
}

List<Json> _toggleIn(List<Json> list, Json person) {
  final handle = nbStr(person['handle']);
  return list.any((p) => nbStr(p['handle']) == handle) ? list.where((p) => nbStr(p['handle']) != handle).toList() : [...list, person];
}

/// New group: a name and people. Pops with the new conversation's id.
class NbNewGroupScreen extends StatefulWidget {
  const NbNewGroupScreen({super.key, required this.api});
  final NeighbourApi api;

  @override
  State<NbNewGroupScreen> createState() => _NbNewGroupScreenState();
}

class _NbNewGroupScreenState extends State<NbNewGroupScreen> {
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  bool _nameMissing = false;
  List<Json> _chosen = [];
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    // Without a name the server refuses the group: say so instead of a dead button.
    if (_name.text.trim().length < 2) {
      setState(() => _nameMissing = true);
      _nameFocus.requestFocus();
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final data = await widget.api.createGroup(_name.text.trim(), [for (final p in _chosen) nbStr(p['handle'])]);
      if (mounted) Navigator.of(context).pop(nbStr(nbMap(data['conversation'])['id']));
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(title: const Text('New group')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          controller: _name,
          focusNode: _nameFocus,
          autofocus: true,
          maxLength: 60,
          onChanged: (_) => setState(() => _nameMissing = false),
          decoration: InputDecoration(
            labelText: tr('Group name'),
            hintText: tr('e.g. Kimironko neighbours'),
            errorText: _nameMissing ? tr('Give the group a name first (2 letters or more).') : null,
            errorMaxLines: 2,
          ),
        ),
        const SizedBox(height: 8),
        Text('Add people', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
        const SizedBox(height: 6),
        NbPeoplePicker(api: widget.api, chosen: _chosen, onToggle: (p) => setState(() => _chosen = _toggleIn(_chosen, p))),
      ]),
      // Kept in view: the people list can be long.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.danger))),
            FilledButton(
              onPressed: _busy ? null : _create,
              child: Text(_busy
                  ? 'Creating…'
                  : _chosen.isEmpty
                      ? 'Create the group'
                      : '${tr('Create the group')} (${_chosen.length + 1})'),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Group info: rename, add and remove people, admins, leave. Pops true after leaving.
class NbGroupInfoScreen extends StatefulWidget {
  const NbGroupInfoScreen({super.key, required this.api, required this.id});
  final NeighbourApi api;
  final String id;

  @override
  State<NbGroupInfoScreen> createState() => _NbGroupInfoScreenState();
}

class _NbGroupInfoScreenState extends State<NbGroupInfoScreen> {
  Json? _conversation;
  String _loadError = '';
  String _error = '';
  bool _adding = false;
  List<Json> _chosen = [];
  TextEditingController? _rename;
  bool _busy = false;

  NeighbourApi get api => widget.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _rename?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await api.conversation(widget.id, limit: 1);
      if (mounted) setState(() => _conversation = nbMap(data['conversation']));
    } catch (e) {
      if (mounted) setState(() => _loadError = nbError(e));
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final conversation = _conversation;
    if (conversation == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Group info')),
        body: Center(child: _loadError.isEmpty ? const CircularProgressIndicator() : Text(_loadError, style: TextStyle(color: c.danger))),
      );
    }
    final admin = nbMap(conversation['group'])['i_am_admin'] == true;
    final members = nbList(conversation['members']);
    final rename = _rename;
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(title: const Text('Group info')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (admin && rename != null)
          Row(children: [
            Expanded(child: TextField(controller: rename, autofocus: true, maxLength: 60, decoration: InputDecoration(labelText: tr('Group name'), counterText: ''))),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        await api.updateGroup(widget.id, {'name': rename.text.trim()});
                        setState(() => _rename = null);
                      }),
              child: const Text('Save'),
            ),
          ])
        else
          Row(children: [
            NbAvatar(name: nbStr(conversation['title']), group: true, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(nbStr(conversation['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: KLType.headline(c.ink)),
                Text('${members.length} ${tr(members.length == 1 ? 'person' : 'people')}', style: KLType.caption(c.inkSecondary)),
              ]),
            ),
            if (admin) TextButton(onPressed: () => setState(() => _rename = TextEditingController(text: nbStr(conversation['title']))), child: const Text('Rename')),
          ]),
        if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.danger))),
        const SizedBox(height: 16),
        if (admin)
          if (_adding) ...[
            // The buttons come first: the people list below can be long.
            Row(children: [
              Expanded(child: Text('Add people', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary))),
              FilledButton(
                onPressed: _chosen.isEmpty || _busy
                    ? null
                    : () => _run(() async {
                          await api.addGroupMembers(widget.id, [for (final p in _chosen) nbStr(p['handle'])]);
                          setState(() {
                            _chosen = [];
                            _adding = false;
                          });
                        }),
                child: const Text('Add'),
              ),
              const SizedBox(width: 8),
              TextButton(onPressed: () => setState(() {
                _adding = false;
                _chosen = [];
              }), child: const Text('Cancel')),
            ]),
            const SizedBox(height: 6),
            NbPeoplePicker(
              api: api,
              chosen: _chosen,
              exclude: [for (final m in members) nbStr(m['handle'])],
              onToggle: (p) => setState(() => _chosen = _toggleIn(_chosen, p)),
            ),
          ] else
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(onPressed: () => setState(() => _adding = true), icon: const Icon(Icons.person_add_alt_1_outlined, size: 18), label: const Text('Add people')),
            ),
        const SizedBox(height: 8),
        for (final member in members)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              NbAvatar(name: nbStr(member['display_name']), online: member['online'] == true, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: nbStr(member['display_name'])),
                      if (member['me'] == true) TextSpan(text: ' (${tr('you')})'),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink),
                  ),
                  if (member['admin'] == true) const Text('ADMIN', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: Color(0xFF8A5332))),
                ]),
              ),
              if (admin && member['me'] != true && nbStr(member['handle']).isNotEmpty) ...[
                TextButton(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: _busy ? null : () => _run(() => api.setGroupAdmin(widget.id, nbStr(member['handle']), member['admin'] != true)),
                  child: Text(member['admin'] == true ? 'Remove admin' : 'Make admin', style: const TextStyle(fontSize: 12)),
                ),
                IconButton(
                  tooltip: tr('Remove from the group'),
                  icon: Icon(Icons.person_remove_outlined, size: 18, color: c.inkTertiary),
                  onPressed: _busy
                      ? null
                      : () async {
                          if (!await nbConfirm(context, tr('Remove this person from the group?'), yes: 'Remove')) return;
                          await _run(() => api.removeGroupMember(widget.id, nbStr(member['handle'])));
                        },
                ),
              ],
            ]),
          ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: c.danger, side: BorderSide(color: c.danger.withValues(alpha: 0.4))),
            onPressed: _busy
                ? null
                : () async {
                    if (!await nbConfirm(context, tr('Leave this group?'), yes: 'Leave group')) return;
                    try {
                      await api.leaveGroup(widget.id);
                      if (context.mounted) Navigator.of(context).pop(true);
                    } catch (e) {
                      if (mounted) setState(() => _error = nbError(e));
                    }
                  },
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Leave group'),
          ),
        ),
      ]),
    );
  }
}

/// My Neighbour settings: name, username, services, privacy, blocked people.
class NbSettingsScreen extends StatefulWidget {
  const NbSettingsScreen({super.key, required this.api});
  final NeighbourApi api;

  @override
  State<NbSettingsScreen> createState() => _NbSettingsScreenState();
}

class _NbSettingsScreenState extends State<NbSettingsScreen> {
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _services = TextEditingController();
  bool _discoverable = true;
  bool _showOnline = true;
  String? _restrictedUntil;
  bool _loaded = false;
  String _loadError = '';
  List<Json> _blocked = [];
  bool _busy = false;
  bool _saved = false;
  String _error = '';

  NeighbourApi get api => widget.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _services.dispose();
    super.dispose();
  }

  void _fill(Json data) {
    final p = nbMap(data['profile']);
    _name.text = nbStr(p['display_name']);
    _username.text = nbStr(p['username']);
    _services.text = (p['services'] is List ? p['services'] as List : const []).join(', ');
    _discoverable = p['discoverable'] != false;
    _showOnline = p['show_online'] != false;
    _restrictedUntil = p['restricted_until'] == null ? null : nbStr(p['restricted_until']);
  }

  Future<void> _load() async {
    try {
      final me = await api.me();
      if (!mounted) return;
      setState(() {
        _fill(me);
        _loaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = nbError(e));
    }
    _loadBlocked();
  }

  Future<void> _loadBlocked() async {
    try {
      final data = await api.blocked();
      if (mounted) setState(() => _blocked = nbList(data['blocked']));
    } catch (_) {}
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = '';
      _saved = false;
    });
    try {
      final data = await api.updateMe({
        'display_name': _name.text.trim(),
        'username': _username.text.trim(),
        'services': _services.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList(),
        'discoverable': _discoverable,
        'show_online': _showOnline,
      });
      if (mounted) {
        setState(() {
          _fill(data);
          _saved = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _date(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    return d == null ? iso : '${d.day}/${d.month}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    void changed() => setState(() => _saved = false);
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(title: const Text('My Neighbour settings')),
      body: !_loaded
          ? Center(child: _loadError.isEmpty ? const CircularProgressIndicator() : Text(_loadError, style: TextStyle(color: c.danger)))
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (_restrictedUntil != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: c.dangerSoft, borderRadius: BorderRadius.circular(12)),
                  child: Text('${tr("You can't send messages until")} ${_date(_restrictedUntil!)}.', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.danger)),
                ),
              TextField(controller: _name, maxLength: 40, onChanged: (_) => changed(), decoration: InputDecoration(labelText: tr('Your name'))),
              TextField(
                controller: _username,
                maxLength: 20,
                onChanged: (value) {
                  final clean = value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_.]'), '');
                  if (clean != value) {
                    _username.value = TextEditingValue(text: clean, selection: TextSelection.collapsed(offset: clean.length));
                  }
                  changed();
                },
                decoration: InputDecoration(labelText: tr('Username (optional)'), prefixText: '@', hintText: 'your_name'),
              ),
              TextField(
                controller: _services,
                maxLength: 220,
                onChanged: (_) => changed(),
                decoration: InputDecoration(
                  labelText: tr('Services I offer (optional)'),
                  hintText: tr('e.g. Plumbing, Electrician'),
                  helperText: tr('People find you under "Other services". Separate several with commas (up to 5).'),
                  helperMaxLines: 3,
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _discoverable,
                onChanged: (v) => setState(() {
                  _discoverable = v;
                  _saved = false;
                }),
                title: const Text('People can find me by name'),
                subtitle: const Text('Off: only people you already talk to can message you.'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _showOnline,
                onChanged: (v) => setState(() {
                  _showOnline = v;
                  _saved = false;
                }),
                title: const Text("Show when I'm online"),
              ),
              if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_error, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.danger))),
              const SizedBox(height: 8),
              Row(children: [
                FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save')),
                const SizedBox(width: 12),
                if (_saved) Text('Saved.', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.success)),
              ]),
              const SizedBox(height: 28),
              Text('Blocked people', style: KLType.headline(c.ink)),
              const SizedBox(height: 6),
              if (_blocked.isEmpty)
                Text("You haven't blocked anyone.", style: KLType.caption(c.inkSecondary))
              else
                for (final person in _blocked)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      NbAvatar(name: nbStr(person['display_name']), size: 32),
                      const SizedBox(width: 12),
                      Expanded(child: Text(nbStr(person['display_name']), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      TextButton(
                        onPressed: () async {
                          try {
                            await api.unblock(nbStr(person['handle']));
                            await _loadBlocked();
                          } catch (e) {
                            if (context.mounted) nbSnack(context, nbError(e));
                          }
                        },
                        child: const Text('Unblock'),
                      ),
                    ]),
                  ),
            ]),
    );
  }
}
