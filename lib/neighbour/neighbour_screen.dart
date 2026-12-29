import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import '../api/api_client.dart' show Json;
import '../design/tokens.dart';
import '../i18n/kl_text.dart';
import '../i18n/language.dart';
import 'conversation_screen.dart';
import 'neighbour_api.dart';
import 'neighbour_ui.dart';
import 'services_screen.dart';

/// Where a read-only inbox row (a kitchen chat, a big event, a taxi ride,
/// support) lives. The role that opened My Neighbour decides how to get there.
typedef NeighbourLinkOpener = void Function(BuildContext context, Json item);

/// My Neighbour (the website's NeighbourPage): messages between people on
/// KitchenLink, whatever their role. Tabs: Chats, Everyone, Groups, Posts.
/// No sockets: an open chat refreshes every 4 s and the lists every 10 s.
class NeighbourScreen extends StatefulWidget {
  const NeighbourScreen({super.key, required this.api, this.onOpenLink, this.phone = '', this.here, this.onSwitchAccount, this.initialTab, this.focusPost = ''});

  /// `posts` opens on Posts (a notification about a comment), with [focusPost]'s comments open.
  final String? initialTab;
  final String focusPost;

  final NeighbourApi api;
  final NeighbourLinkOpener? onOpenLink;

  /// "Switch account", kept in sight on every tab: given by the marketplace
  /// (a customer's accounts); kitchens and delivery workers have none here.
  final Future<void> Function(BuildContext context)? onSwitchAccount;

  /// For Nearby services: the person's mobile money number and position, when known.
  final String phone;
  final ({double lat, double lng})? here;

  @override
  State<NeighbourScreen> createState() => _NeighbourScreenState();
}

class _NeighbourScreenState extends State<NeighbourScreen> {
  late String _tab = widget.initialTab == 'posts' ? 'posts' : 'chats';
  late bool _autoSwitched = widget.initialTab == 'posts';

  /// The open chat, shown in the body like the website (`?c=`): in place of
  /// the list on a phone, beside it on a wide screen.
  String? _selected;

  /// The website's `md` breakpoint: from here the list and the chat sit side by side.
  static const _wide = 768.0;

  NeighbourApi get api => widget.api;

  void _onInboxEmpty() {
    if (_autoSwitched || !mounted) return;
    _autoSwitched = true;
    setState(() => _tab = 'people');
  }

  void _setTab(String tab) => setState(() {
        _autoSwitched = true;
        _tab = tab;
      });

  Future<void> _openConversation(String id) async {
    if (mounted) setState(() => _selected = id);
  }

  void _closeConversation() => setState(() => _selected = null);

  Future<void> _findPeople() async {
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => NbFindPeopleScreen(api: api)));
    if (id != null && id.isNotEmpty) await _openConversation(id);
  }

  Widget _conversation(String id, {required bool narrow}) => NbConversationView(
        key: ValueKey(id),
        api: api,
        id: id,
        onBack: narrow ? _closeConversation : null,
        onClosed: _closeConversation,
      );

  Widget _list(BuildContext context) {
    final c = nbColors(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(children: [
            for (final (key, label, icon) in const [
              ('chats', 'Chats', Icons.chat_bubble_outline_rounded),
              ('people', 'Everyone', Icons.people_outline_rounded),
              ('groups', 'Groups', Icons.groups_outlined),
              ('posts', 'Posts', Icons.campaign_outlined),
            ])
              Expanded(child: _Tab(label: label, icon: icon, selected: _tab == key, onTap: () => _setTab(key))),
          ]),
        ),
        if (widget.onSwitchAccount != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Material(
              color: c.espresso,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                key: const ValueKey('neighbour-switch-account'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => widget.onSwitchAccount!(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(children: [
                    Icon(Icons.swap_horiz_rounded, size: 18, color: c.onEspresso),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Switch account', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: c.onEspresso))),
                    Icon(Icons.chevron_right_rounded, size: 18, color: c.onEspresso),
                  ]),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Material(
            color: c.warningSoft,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NbServicesScreen(api: api, phone: widget.phone, here: widget.here))),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(children: [
                  Icon(Icons.content_cut_rounded, size: 16, color: c.ink),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Nearby services: book and pay', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.ink))),
                  Icon(Icons.chevron_right_rounded, size: 18, color: c.ink),
                ]),
              ),
            ),
          ),
        ),
        Expanded(
          child: switch (_tab) {
            'people' => NbPeopleList(api: api, onOpened: _openConversation),
            'groups' => _GroupsList(api: api, onOpen: _openConversation),
            'posts' => NbPostsFeed(api: api, onOpened: _openConversation, focusPost: widget.focusPost),
            _ => _Inbox(
                api: api,
                onOpen: _openConversation,
                onOpenLink: widget.onOpenLink,
                onFind: () => _setTab('people'),
                onEmpty: _onInboxEmpty,
              ),
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final selected = _selected;
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= _wide;
      return PopScope(
        // Back closes an open chat first (a phone shows it in place of the list).
        canPop: selected == null || wide,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _selected != null) _closeConversation();
        },
        child: Scaffold(
          backgroundColor: c.canvas,
          appBar: AppBar(
            title: const Text('My Neighbour'),
            actions: [
              IconButton(tooltip: tr('Find people'), icon: const Icon(Icons.person_add_alt_1_outlined), onPressed: _findPeople),
              IconButton(
                tooltip: tr('My Neighbour settings'),
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NbSettingsScreen(api: api))),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(width: 360, child: _list(context)),
                    VerticalDivider(width: 1, thickness: 1, color: c.line),
                    Expanded(
                      child: ColoredBox(
                        color: c.surface,
                        child: selected != null
                            ? _conversation(selected, narrow: false)
                            // Wide screens, as on the website: people offering a service beside
                            // the posts, otherwise the posts so everyone sees them straight away.
                            : _tab == 'posts'
                                ? NbPeopleList(api: api, providers: true, onOpened: _openConversation)
                                : NbPostsFeed(api: api, onOpened: _openConversation),
                      ),
                    ),
                  ])
                // A phone: the chat takes the list's place in the body; the list keeps
                // its tab, filter and search for when the person comes back.
                : IndexedStack(
                    index: selected == null ? 0 : 1,
                    sizing: StackFit.expand,
                    children: [
                      _list(context),
                      if (selected != null) ColoredBox(color: c.surface, child: _conversation(selected, narrow: true)) else const SizedBox.shrink(),
                    ],
                  ),
          ),
        ),
      );
    });
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final fg = selected ? c.onPrimary : c.inkSecondary;
    return Semantics(
      selected: selected,
      button: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Material(
          color: selected ? c.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 4),
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

const _categoryLabel = {'direct': 'Person', 'group': 'Group', 'order': 'Kitchen', 'event': 'Big event', 'taxi': 'Taxi', 'support': 'Support'};

class _Inbox extends StatefulWidget {
  const _Inbox({required this.api, required this.onOpen, required this.onFind, required this.onEmpty, this.onOpenLink});
  final NeighbourApi api;
  final Future<void> Function(String id) onOpen;
  final NeighbourLinkOpener? onOpenLink;
  final VoidCallback onFind;
  final VoidCallback onEmpty;

  @override
  State<_Inbox> createState() => _InboxState();
}

class _InboxState extends State<_Inbox> with NbPolling<_Inbox> {
  String _filter = 'all';
  final _q = TextEditingController();
  Timer? _debounce;
  List<Json>? _items;
  String _error = '';
  int _seq = 0;

  @override
  NeighbourApi get pollApi => widget.api;
  @override
  Duration get pollEvery => const Duration(seconds: 10);

  @override
  void initState() {
    super.initState();
    startPolling();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  @override
  Future<void> poll() async {
    if (_filter == 'services') return;
    final seq = ++_seq;
    final q = _q.text.trim();
    try {
      final data = await widget.api.inbox(filter: _filter, q: q.isEmpty ? null : q);
      if (!mounted || seq != _seq) return;
      final items = nbList(data['conversations']);
      setState(() {
        _items = items;
        _error = '';
      });
      if (items.isEmpty && _filter == 'all' && q.isEmpty) widget.onEmpty();
    } catch (e) {
      if (mounted && seq == _seq && _items == null) setState(() => _error = nbError(e));
    }
  }

  void _setFilter(String filter) {
    setState(() {
      _filter = filter;
      _items = null;
      _error = '';
    });
    poll();
  }

  void _open(Json item) {
    if (item['read_only'] == true) {
      final opener = widget.onOpenLink;
      if (opener != null) {
        opener(context, item);
      } else {
        nbSnack(context, 'Open this from the website.');
      }
      return;
    }
    widget.onOpen(nbStr(item['id']));
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final services = _filter == 'services';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Messages with people on KitchenLink', style: KLType.caption(c.inkSecondary)),
          if (!services) ...[
            const SizedBox(height: 8),
            NbSearchField(
              controller: _q,
              hint: 'Search conversations',
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 350), poll);
              },
            ),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (key, label) in const [('all', 'All'), ('unread', 'Unread'), ('archived', 'Archived'), ('services', 'Other services')])
              NbChip(label: label, selected: _filter == key, icon: key == 'services' ? Icons.build_rounded : null, onTap: () => _setFilter(key)),
          ]),
        ]),
      ),
      Divider(height: 1, color: c.line),
      Expanded(
        child: services
            ? NbPeopleList(api: widget.api, providers: true, onOpened: widget.onOpen)
            : _error.isNotEmpty
                ? _Message(_error, error: true)
                : _items == null
                    ? const Center(child: CircularProgressIndicator())
                    : _items!.isEmpty
                        ? _Empty(
                            title: 'No conversations yet',
                            text: 'Pick anyone on KitchenLink and say hello.',
                            action: 'See everyone',
                            onAction: widget.onFind,
                          )
                        : RefreshIndicator(
                            onRefresh: poll,
                            child: ListView.separated(
                              itemCount: _items!.length,
                              separatorBuilder: (_, _) => Divider(height: 1, indent: 68, color: c.line),
                              itemBuilder: (_, i) => _InboxRow(item: _items![i], onTap: () => _open(_items![i])),
                            ),
                          ),
      ),
    ]);
  }
}

class _InboxRow extends StatelessWidget {
  const _InboxRow({required this.item, required this.onTap});
  final Json item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final unread = nbInt(item['unread_count']);
    final category = nbStr(item['category']);
    final readOnly = item['read_only'] == true;
    final preview = nbStr(item['last_message_preview']);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          NbAvatar(name: nbStr(item['title']), online: nbMap(item['with'])['online'] == true, group: category == 'group'),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(nbStr(item['title']),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w700, color: c.ink)),
                ),
                const SizedBox(width: 8),
                Text(nbTime(item['last_message_at']), style: TextStyle(fontSize: 10, color: c.inkTertiary)),
              ]),
              const SizedBox(height: 2),
              Row(children: [
                if (category != 'direct' && _categoryLabel[category] != null) ...[
                  Text(_categoryLabel[category]!.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: const Color(0xFF8A5332))),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      if (item['last_message_mine'] == true) TextSpan(text: '${tr('You')}: '),
                      TextSpan(text: preview),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: unread > 0 ? c.ink : c.inkSecondary, fontWeight: unread > 0 ? FontWeight.w600 : FontWeight.w400),
                  ),
                ),
                if (unread > 0)
                  Container(
                    margin: const EdgeInsets.only(left: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    constraints: const BoxConstraints(minWidth: 20),
                    decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(10)),
                    child: Text('$unread', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: c.onPrimary)),
                  ),
                if (readOnly) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.open_in_new_rounded, size: 14, color: c.inkTertiary)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.error = false});
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return Padding(padding: const EdgeInsets.all(24), child: Text(text, style: TextStyle(fontSize: 14, color: error ? c.danger : c.inkTertiary)));
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.text, this.action, this.onAction});
  final String title;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return ListView(padding: const EdgeInsets.all(32), children: [
      Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c.ink)),
      const SizedBox(height: 4),
      Text(text, textAlign: TextAlign.center, style: KLType.caption(c.inkSecondary)),
      if (action != null) Center(child: TextButton(onPressed: onAction, child: Text(action!))),
    ]);
  }
}

/// Everyone who can be found ("Everyone"), or only people offering a
/// service ("Other services"), with search and paging (the website's FindPeople).
class NbPeopleList extends StatefulWidget {
  const NbPeopleList({super.key, required this.api, required this.onOpened, this.providers = false, this.autofocus = false});
  final NeighbourApi api;
  final Future<void> Function(String conversationId) onOpened;
  final bool providers;
  final bool autofocus;

  @override
  State<NbPeopleList> createState() => _NbPeopleListState();
}

class _NbPeopleListState extends State<NbPeopleList> {
  final _q = TextEditingController();
  Timer? _debounce;
  String _term = '';
  int _page = 1;
  Json? _data;
  String _error = '';
  String _openError = '';
  bool _opening = false;
  int _seq = 0;

  bool get _oneLetter => _term.replaceFirst(RegExp('^@'), '').length == 1;
  bool get _everyone => _term.replaceFirst(RegExp('^@'), '').isEmpty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_oneLetter) return;
    final seq = ++_seq;
    try {
      final data = await widget.api.searchPeople(q: _term.isEmpty ? null : _term, page: _page, providers: widget.providers);
      if (mounted && seq == _seq) {
        setState(() {
          _data = data;
          _error = '';
        });
      }
    } catch (e) {
      if (mounted && seq == _seq) setState(() => _error = nbError(e));
    }
  }

  Future<void> _open(String handle) async {
    setState(() {
      _opening = true;
      _openError = '';
    });
    try {
      final data = await widget.api.open(handle);
      final id = nbStr(nbMap(data['conversation'])['id']);
      if (mounted) setState(() => _opening = false);
      await widget.onOpened(id);
    } catch (e) {
      if (mounted) {
        setState(() {
          _opening = false;
          _openError = nbError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final people = nbList(_data?['people']);
    final hasMore = nbMap(_data?['meta'])['has_more'] == true;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
      Text(widget.providers ? 'Other services' : 'Everyone on KitchenLink', style: KLType.headline(c.ink)),
      const SizedBox(height: 2),
      Text(
        widget.providers
            ? 'People who offer a service, like plumbing or repairs. Search by service or name.'
            : 'Pick anyone and send a message. Recently active people first.',
        style: KLType.caption(c.inkSecondary),
      ),
      const SizedBox(height: 10),
      NbSearchField(
        controller: _q,
        autofocus: widget.autofocus,
        maxLength: 40,
        hint: widget.providers ? 'Service or name, e.g. plumber' : 'Name or @username',
        onChanged: (value) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 350), () {
            setState(() {
              _term = value.trim();
              _page = 1;
            });
            _load();
          });
        },
      ),
      const SizedBox(height: 6),
      Row(children: [
        Icon(Icons.verified_user_outlined, size: 14, color: c.inkTertiary),
        const SizedBox(width: 4),
        Expanded(child: Text('Phone numbers and emails are never shown.', style: TextStyle(fontSize: 11, color: c.inkTertiary))),
      ]),
      if (_openError.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_openError, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.danger))),
      const SizedBox(height: 8),
      if (_oneLetter)
        Text('Type at least 2 letters of a name.', style: KLType.body(c.inkTertiary))
      else if (_error.isNotEmpty)
        Text(_error, style: KLType.body(c.danger))
      else if (_data == null)
        const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
      else if (people.isEmpty)
        Text(
          widget.providers
              ? (_everyone ? 'Nobody offers a service yet.' : 'Nobody offers this yet. Try a post: someone may help.')
              : (_everyone ? 'Nobody else is here yet.' : 'Nobody found.'),
          style: KLType.body(c.inkSecondary),
        )
      else ...[
        for (final person in people)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              NbAvatar(name: nbStr(person['display_name']), online: person['online'] == true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(nbStr(person['display_name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink)),
                  if (nbStr(person['username']).isNotEmpty)
                    Text('@${nbStr(person['username'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.inkSecondary)),
                  NbServiceTags(services: [for (final s in (person['services'] is List ? person['services'] as List : const [])) '$s']),
                ]),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 14)),
                onPressed: _opening ? null : () => _open(nbStr(person['handle'])),
                child: const Text('Message'),
              ),
            ]),
          ),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          if (_page > 1)
            TextButton(onPressed: () {
              setState(() => _page--);
              _load();
            }, child: const Text('Previous'))
          else
            const SizedBox.shrink(),
          if (hasMore)
            TextButton(onPressed: () {
              setState(() => _page++);
              _load();
            }, child: const Text('More people')),
        ]),
      ],
    ]);
  }
}

class _GroupsList extends StatefulWidget {
  const _GroupsList({required this.api, required this.onOpen});
  final NeighbourApi api;
  final Future<void> Function(String id) onOpen;

  @override
  State<_GroupsList> createState() => _GroupsListState();
}

class _GroupsListState extends State<_GroupsList> with NbPolling<_GroupsList> {
  List<Json>? _items;
  String _error = '';

  @override
  NeighbourApi get pollApi => widget.api;
  @override
  Duration get pollEvery => const Duration(seconds: 10);

  @override
  void initState() {
    super.initState();
    startPolling();
  }

  @override
  Future<void> poll() async {
    try {
      final data = await widget.api.inbox(category: 'group');
      if (mounted) {
        setState(() {
          _items = nbList(data['conversations']);
          _error = '';
        });
      }
    } catch (e) {
      if (mounted && _items == null) setState(() => _error = nbError(e));
    }
  }

  Future<void> _newGroup() async {
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => NbNewGroupScreen(api: widget.api)));
    if (id != null && id.isNotEmpty) await widget.onOpen(id);
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final items = _items;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Row(children: [
          Expanded(child: Text('Talk with several people at once', style: KLType.caption(c.inkSecondary))),
          FilledButton.icon(
            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: _newGroup,
            icon: const Icon(Icons.group_add_outlined, size: 18),
            label: const Text('New group'),
          ),
        ]),
      ),
      Divider(height: 1, color: c.line),
      Expanded(
        child: _error.isNotEmpty
            ? _Message(_error, error: true)
            : items == null
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                    ? _Empty(title: 'No groups yet', text: 'Make one and add people to it.', action: 'New group', onAction: _newGroup)
                    : RefreshIndicator(
                        onRefresh: poll,
                        child: ListView.separated(
                          itemCount: items.length,
                          separatorBuilder: (_, _) => Divider(height: 1, indent: 68, color: c.line),
                          itemBuilder: (_, i) => _InboxRow(item: items[i], onTap: () => widget.onOpen(nbStr(items[i]['id']))),
                        ),
                      ),
      ),
    ]);
  }
}

/// Posts: "I need …", anyone who can help sends a message (the website's PostsFeed).
class NbPostsFeed extends StatefulWidget {
  const NbPostsFeed({super.key, required this.api, required this.onOpened, this.focusPost = ''});
  final NeighbourApi api;

  /// A post whose comments open at once (a notification about a comment).
  final String focusPost;
  final Future<void> Function(String conversationId) onOpened;

  @override
  State<NbPostsFeed> createState() => _NbPostsFeedState();
}

class _NbPostsFeedState extends State<NbPostsFeed> with NbPolling<NbPostsFeed> {
  final _q = TextEditingController();
  Timer? _debounce;
  bool _mine = false;
  int _page = 1;
  Json? _data;
  String _error = '';
  String _openError = '';
  int _seq = 0;

  @override
  NeighbourApi get pollApi => widget.api;
  @override
  Duration get pollEvery => const Duration(seconds: 30);

  @override
  void initState() {
    super.initState();
    startPolling();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  @override
  Future<void> poll() async {
    final seq = ++_seq;
    final q = _q.text.trim();
    try {
      final data = await widget.api.posts(q: q.isEmpty ? null : q, mine: _mine, page: _page);
      if (mounted && seq == _seq) {
        setState(() {
          _data = data;
          _error = '';
        });
      }
    } catch (e) {
      if (mounted && seq == _seq && _data == null) setState(() => _error = nbError(e));
    }
  }

  Future<void> _message(String handle) async {
    setState(() => _openError = '');
    try {
      final data = await widget.api.open(handle);
      await widget.onOpened(nbStr(nbMap(data['conversation'])['id']));
    } catch (e) {
      if (mounted) setState(() => _openError = nbError(e));
    }
  }

  Future<void> _compose() async {
    final posted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PostComposer(api: widget.api),
    );
    if (posted == true && mounted) {
      setState(() {
        _mine = false;
        _page = 1;
      });
      poll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final posts = nbList(_data?['posts']);
    final meta = nbMap(_data?['meta']);
    final hasOlder = _page * (nbInt(meta['limit']) == 0 ? 20 : nbInt(meta['limit'])) < nbInt(meta['total']);
    return RefreshIndicator(
      onRefresh: poll,
      child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Ask for a service. Anyone who can help sends you a message.', style: KLType.caption(c.inkSecondary)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14)),
              onPressed: _compose,
              icon: const Icon(Icons.campaign_outlined, size: 18),
              label: const Text('What do you need help with?'),
            ),
            const SizedBox(height: 8),
            NbSearchField(
              controller: _q,
              hint: 'Search posts',
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 350), () {
                  setState(() => _page = 1);
                  poll();
                });
              },
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final (value, label) in const [(false, 'All posts'), (true, 'My posts')])
                NbChip(
                  label: label,
                  selected: _mine == value,
                  onTap: () {
                    setState(() {
                      _mine = value;
                      _page = 1;
                      _data = null;
                    });
                    poll();
                  },
                ),
            ]),
            if (_openError.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_openError, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.danger))),
          ]),
        ),
        Divider(height: 1, color: c.line),
        if (_error.isNotEmpty)
          _Message(_error, error: true)
        else if (_data == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (posts.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(_mine ? 'You have not posted yet.' : 'No posts yet. Be the first to ask.', textAlign: TextAlign.center, style: KLType.body(c.inkSecondary)),
          )
        else ...[
          for (final post in posts) _PostCard(key: ValueKey('post-${nbStr(post['id'])}'), api: widget.api, post: post, onMessage: _message, onChanged: poll, startOpen: nbStr(post['id']) == widget.focusPost),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              if (_page > 1)
                TextButton(onPressed: () {
                  setState(() => _page--);
                  poll();
                }, child: const Text('Newer posts'))
              else
                const SizedBox.shrink(),
              if (hasOlder)
                TextButton(onPressed: () {
                  setState(() => _page++);
                  poll();
                }, child: const Text('Older posts')),
            ]),
          ),
        ],
      ]),
    );
  }
}

class _PostCard extends StatefulWidget {
  const _PostCard({super.key, required this.api, required this.post, required this.onMessage, required this.onChanged, this.startOpen = false});
  final NeighbourApi api;
  final Json post;
  final Future<void> Function(String handle) onMessage;
  final Future<void> Function() onChanged;
  final bool startOpen;

  @override
  State<_PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<_PostCard> {
  late bool _comments = widget.startOpen;

  NeighbourApi get api => widget.api;
  Json get post => widget.post;
  Future<void> Function(String handle) get onMessage => widget.onMessage;
  Future<void> Function() get onChanged => widget.onChanged;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final count = nbInt(post['comment_count']);
    final author = nbMap(post['author']);
    final media = nbMap(post['media']);
    final service = nbStr(post['service']);
    final handle = nbStr(author['handle']);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          NbAvatar(name: nbStr(author['display_name']), online: author['online'] == true, size: 32),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(nbStr(author['display_name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink)),
              Text(nbStr(post['edited_at']).isEmpty ? nbTime(post['created_at']) : '${nbTime(post['created_at'])} · ${tr('Edited')}', style: TextStyle(fontSize: 10, color: c.inkTertiary)),
            ]),
          ),
          if (service.isNotEmpty) Flexible(child: NbServiceTags(services: [service])),
        ]),
        const SizedBox(height: 8),
        Text(nbStr(post['body']), style: KLType.body(c.ink)),
        if (media.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: NbAttachment(api: api, attachment: {
              'url': media['url'],
              'type': media['type'],
              'name': media['kind'] == 'video' ? 'Video' : 'Photo',
            }),
          ),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // The buttons wrap onto a second line on a narrow phone (or in Kinyarwanda).
          Expanded(
            child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          OutlinedButton.icon(
            key: ValueKey('post-comments-${nbStr(post['id'])}'),
            style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: () => setState(() => _comments = !_comments),
            icon: const Icon(Icons.mode_comment_outlined, size: 16),
            label: Text(count == 0 ? 'Comment' : count == 1 ? '1 comment' : '$count comments'),
          ),
          if (post['mine'] == true)
            TextButton.icon(
              key: ValueKey('post-edit-${nbStr(post['id'])}'),
              style: TextButton.styleFrom(foregroundColor: c.inkSecondary, visualDensity: VisualDensity.compact),
              onPressed: () async {
                final saved = await showModalBottomSheet<bool>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => _PostEditor(api: api, post: post),
                );
                if (saved == true) await onChanged();
              },
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Edit'),
            ),
          if (post['mine'] == true)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: c.inkSecondary, visualDensity: VisualDensity.compact),
              onPressed: () async {
                if (!await nbConfirm(context, tr('Delete this post?'), yes: 'Delete')) return;
                try {
                  await api.deletePost(nbStr(post['id']));
                  await onChanged();
                } catch (e) {
                  if (context.mounted) nbSnack(context, nbError(e));
                }
              },
              icon: const Icon(Icons.delete_outline_rounded, size: 16),
              label: const Text('Delete'),
            )
          else ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: handle.isEmpty ? null : () => onMessage(handle),
              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
              label: const Text('Message'),
            ),
          ],
            ]),
          ),
          if (post['mine'] != true)
            IconButton(
              tooltip: tr('Report this post'),
              icon: Icon(Icons.flag_outlined, size: 18, color: c.inkTertiary),
              onPressed: () async {
                final sent = await showNbReport(context, api: api, handle: handle, name: nbStr(author['display_name']), postId: nbStr(post['id']));
                if (sent) await onChanged();
              },
            ),
        ]),
        if (_comments) _PostComments(api: api, postId: nbStr(post['id']), onMessage: onMessage, onChanged: onChanged),
      ]),
    );
  }
}

/// Comments under a post (the website's PostComments): anyone comments, anyone
/// replies (one level); "Message" opens a chat with that person.
class _PostComments extends StatefulWidget {
  const _PostComments({required this.api, required this.postId, required this.onMessage, required this.onChanged});
  final NeighbourApi api;
  final String postId;
  final Future<void> Function(String handle) onMessage;
  final Future<void> Function() onChanged;

  @override
  State<_PostComments> createState() => _PostCommentsState();
}

class _PostCommentsState extends State<_PostComments> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;
  Json? _data;
  String _error = '';
  String _sendError = '';
  Json? _replyTo;
  bool _sending = false;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.postComments(widget.postId, page: _page);
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = '';
      });
    } catch (e) {
      if (mounted && _data == null) setState(() => _error = nbError(e));
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _sendError = '';
    });
    try {
      await widget.api.addPostComment(widget.postId, body, parentId: _replyTo == null ? null : nbStr(_replyTo!['id']));
      _text.clear();
      if (mounted) setState(() => _replyTo = null);
      await _load();
      await widget.onChanged();
    } catch (e) {
      if (mounted) setState(() => _sendError = nbError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(Json comment) async {
    if (!await nbConfirm(context, tr('Delete this comment?'), yes: 'Delete')) return;
    try {
      await widget.api.deletePostComment(widget.postId, nbStr(comment['id']));
      await _load();
      await widget.onChanged();
    } catch (e) {
      if (mounted) nbSnack(context, nbError(e));
    }
  }

  void _reply(Json comment) {
    setState(() => _replyTo = comment);
    _focus.requestFocus();
  }

  void _toPage(int page) {
    setState(() => _page = page);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final comments = nbList(_data?['comments']);
    final meta = nbMap(_data?['meta']);
    final limit = nbInt(meta['limit']) == 0 ? 20 : nbInt(meta['limit']);
    final more = _page * limit < nbInt(meta['total']);
    Widget row(Json comment, {bool reply = false}) => _CommentRow(
          comment: comment,
          reply: reply,
          onReply: () => _reply(comment),
          onMessage: widget.onMessage,
          onDelete: () => _delete(comment),
        );
    return Padding(
      key: const ValueKey('post-comments'),
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_error.isNotEmpty)
          Text(_error, style: TextStyle(fontSize: 12, color: c.danger))
        else if (_data == null)
          const Padding(padding: EdgeInsets.all(8), child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))))
        else if (comments.isEmpty)
          Text('No comments yet. Be the first to comment.', style: KLType.caption(c.inkSecondary))
        else ...[
          if (_page > 1) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => _toPage(_page - 1), child: const Text('Earlier comments'))),
          for (final comment in comments) ...[
            row(comment),
            for (final r in nbList(comment['replies'])) Padding(padding: const EdgeInsets.only(left: 36), child: row(r, reply: true)),
          ],
          if (more) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => _toPage(_page + 1), child: const Text('More comments'))),
        ],
        const SizedBox(height: 6),
        if (_replyTo != null)
          Row(children: [
            Icon(Icons.subdirectory_arrow_right_rounded, size: 14, color: c.inkTertiary),
            const SizedBox(width: 4),
            Text('Replying to', style: TextStyle(fontSize: 11, color: c.inkSecondary)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(nbStr(nbMap(_replyTo!['author'])['display_name']),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.ink)),
            ),
            IconButton(
              tooltip: tr('Cancel reply'),
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded, size: 14, color: c.inkTertiary),
              onPressed: () => setState(() => _replyTo = null),
            ),
          ]),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: TextField(
              key: const ValueKey('post-comment-field'),
              controller: _text,
              focusNode: _focus,
              minLines: 1,
              maxLines: 4,
              maxLength: 500,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(isDense: true, counterText: '', hintText: tr(_replyTo == null ? 'Write a comment…' : 'Write a reply…')),
            ),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            key: const ValueKey('post-comment-send'),
            tooltip: tr('Send comment'),
            onPressed: _text.text.trim().isEmpty || _sending ? null : _send,
            icon: _sending ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded, size: 18),
          ),
        ]),
        if (_sendError.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(_sendError, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.danger))),
      ]),
    );
  }
}

/// One comment or reply: the name ("Author" for the poster), the text, Reply, Message and Delete.
class _CommentRow extends StatelessWidget {
  const _CommentRow({required this.comment, required this.onReply, required this.onMessage, required this.onDelete, this.reply = false});
  final Json comment;
  final VoidCallback onReply;
  final Future<void> Function(String handle) onMessage;
  final VoidCallback onDelete;
  final bool reply;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final author = nbMap(comment['author']);
    final handle = nbStr(author['handle']);
    final id = nbStr(comment['id']);
    final small = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.inkSecondary);
    Widget action(String label, VoidCallback onTap, String key) => InkWell(
          key: ValueKey(key),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), child: Text(label, style: small)),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        NbAvatar(name: nbStr(author['display_name']), online: author['online'] == true, size: reply ? 24 : 28),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                    child: Text(nbStr(author['display_name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.ink)),
                  ),
                  if (comment['by_post_author'] == true) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: c.espresso, borderRadius: BorderRadius.circular(99)),
                      child: Text('Author', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: c.onEspresso)),
                    ),
                  ],
                ]),
                const SizedBox(height: 2),
                Text(nbStr(comment['body']), style: KLType.body(c.ink)),
              ]),
            ),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Padding(padding: const EdgeInsets.only(left: 6, right: 2), child: Text(nbTime(comment['created_at']), style: TextStyle(fontSize: 10, color: c.inkTertiary))),
              action('Reply', onReply, 'comment-reply-$id'),
              if (comment['mine'] != true && handle.isNotEmpty) action('Message', () => onMessage(handle), 'comment-message-$id'),
              if (comment['can_delete'] == true) action('Delete', onDelete, 'comment-delete-$id'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// The author changes a post's text or service (the photo or video stays).
class _PostEditor extends StatefulWidget {
  const _PostEditor({required this.api, required this.post});
  final NeighbourApi api;
  final Json post;

  @override
  State<_PostEditor> createState() => _PostEditorState();
}

class _PostEditorState extends State<_PostEditor> {
  late final _body = TextEditingController(text: nbStr(widget.post['body']));
  late final _service = TextEditingController(text: nbStr(widget.post['service']));
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _body.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await widget.api.updatePost(nbStr(widget.post['id']), body: _body.text.trim(), service: _service.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Edit post', style: KLType.title(c.ink)),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('post-edit-body'),
            controller: _body,
            autofocus: true,
            maxLines: 4,
            minLines: 3,
            maxLength: kNeighbourMaxLength,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(hintText: tr('e.g. I need a plumber in Remera today. Who can help?')),
          ),
          TextField(
            key: const ValueKey('post-edit-service'),
            controller: _service,
            maxLength: 40,
            decoration: InputDecoration(hintText: tr('Service (optional), e.g. Plumbing')),
          ),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.danger))),
          Row(children: [
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
            const Spacer(),
            FilledButton(
              key: const ValueKey('post-edit-save'),
              onPressed: _body.text.trim().length < 3 || _busy ? null : _save,
              child: Text(_busy ? 'Saving…' : 'Save'),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _PostComposer extends StatefulWidget {
  const _PostComposer({required this.api});
  final NeighbourApi api;

  @override
  State<_PostComposer> createState() => _PostComposerState();
}

class _PostComposerState extends State<_PostComposer> {
  final _body = TextEditingController();
  final _service = TextEditingController();
  NbFile? _file;
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _body.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _post() async {
    if (_body.text.trim().length < 3 || _busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await widget.api.createPost(_body.text.trim(), service: _service.text.trim(), mediaName: _file?.name, media: _file?.bytes);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('What do you need help with?', style: KLType.title(c.ink)),
          const SizedBox(height: 12),
          TextField(
            controller: _body,
            autofocus: true,
            maxLines: 4,
            minLines: 3,
            maxLength: kNeighbourMaxLength,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(hintText: tr('e.g. I need a plumber in Remera today. Who can help?')),
          ),
          TextField(
            controller: _service,
            maxLength: 40,
            decoration: InputDecoration(hintText: tr('Service (optional), e.g. Plumbing')),
          ),
          if (_file != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InputChip(
                avatar: Icon(_file!.isVideo ? Icons.videocam_outlined : Icons.image_outlined, size: 18),
                label: Text(_file!.name, overflow: TextOverflow.ellipsis),
                onDeleted: () => setState(() => _file = null),
                deleteButtonTooltipMessage: tr('Remove file'),
              ),
            ),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.danger))),
          Row(children: [
            OutlinedButton.icon(
              onPressed: () async {
                final file = await nbPickFile(context, allowPdf: false);
                if (file != null && mounted) setState(() => _file = file);
              },
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: const Text('Photo or video'),
            ),
            const Spacer(),
            FilledButton(onPressed: _body.text.trim().length < 3 || _busy ? null : _post, child: Text(_busy ? 'Posting…' : 'Post')),
          ]),
        ]),
      ),
    );
  }
}
