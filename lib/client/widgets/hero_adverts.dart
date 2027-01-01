import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart' show Json;
import '../../design/motion.dart';
import '../client_theme.dart';
import '../customer_api.dart';
import '../market_nav.dart';
import '../models.dart' show formatRwf;
import 'cards.dart';

/// The adverts at the top of a service (the website's HeroAdverts,
/// `GET /home/hero-adverts?service=`): a picture with its title and a short
/// description under it, turning to the next every few seconds (the
/// server's `interval_seconds`, 5). It waits while a finger is on it; the
/// dots move by hand. With reduce motion on, the pictures swap without
/// sliding. A tap opens the advert's `link` through [MarketNav.openLink].
class HeroAdverts extends StatefulWidget {
  const HeroAdverts({super.key, required this.service});

  /// food, grocery, taxi or marketplace.
  final String service;

  @override
  State<HeroAdverts> createState() => _HeroAdvertsState();
}

class _HeroAdvertsState extends State<HeroAdverts> {
  final _pages = PageController();
  Timer? _timer;
  List<Json>? _adverts;
  int _weekPrice = 0;
  int _index = 0;
  bool _touching = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await context.read<CustomerApi>().heroAdverts(widget.service);
      if (!mounted) return;
      final list = [for (final a in (data['adverts'] is List ? data['adverts'] as List : const [])) if (a is Map) a.cast<String, dynamic>()];
      final seconds = (data['interval_seconds'] is num ? (data['interval_seconds'] as num).toInt() : 5).clamp(2, 60);
      final advertise = data['advertise'];
      setState(() {
        _adverts = list;
        _weekPrice = advertise is Map && advertise['price_per_week_rwf'] is num ? (advertise['price_per_week_rwf'] as num).toInt() : 0;
      });
      _timer?.cancel();
      if (list.length > 1) _timer = Timer.periodic(Duration(seconds: seconds), (_) => _next());
    } catch (_) {
      // Adverts are extra: if they can't load, the service shows without them.
      if (mounted) setState(() => _adverts = const []);
    }
  }

  void _next() {
    final count = _adverts?.length ?? 0;
    if (!mounted || _touching || count < 2 || !_pages.hasClients) return;
    final to = (_index + 1) % count;
    if (reduceMotion(context)) {
      _pages.jumpToPage(to);
    } else {
      _pages.animateToPage(to, duration: const Duration(milliseconds: 600), curve: Curves.easeInOutCubic);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  String _s(Object? v) => v == null ? '' : '$v';

  @override
  Widget build(BuildContext context) {
    final adverts = _adverts;
    if (adverts == null) {
      return Container(height: 250, decoration: BoxDecoration(color: K.stone100, borderRadius: BorderRadius.circular(24)));
    }
    if (adverts.isEmpty) return const SizedBox.shrink();
    final api = context.read<CustomerApi>();
    return Column(
      key: Key('hero-adverts-${widget.service}'),
      children: [
        Listener(
          onPointerDown: (_) => _touching = true,
          onPointerUp: (_) => _touching = false,
          onPointerCancel: (_) => _touching = false,
          child: LayoutBuilder(builder: (context, box) {
            // The picture keeps a wide shape; the words get room under it.
            final picture = (box.maxWidth * 0.5).clamp(150.0, 300.0);
            return SizedBox(
              height: picture + 92,
              child: PageView.builder(
                controller: _pages,
                itemCount: adverts.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) {
                  final ad = adverts[i];
                  final link = _s(ad['link']);
                  return Semantics(
                    label: '${tr(_s(ad['title']))}. ${tr(_s(ad['text']))}',
                    button: link.isNotEmpty,
                    excludeSemantics: true,
                    child: Material(
                      color: K.surface,
                      borderRadius: BorderRadius.circular(24),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: link.isEmpty ? null : () => MarketNav.openLink(context, link),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          SizedBox(
                            height: picture,
                            child: NetImage(url: api.media(_s(ad['image_url'])), aspect: box.maxWidth / picture, fallback: Icon(Icons.campaign_outlined, size: 34, color: K.stone300)),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(_s(ad['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: kText(16, weight: FontWeight.w800, color: K.gray900)),
                                const SizedBox(height: 4),
                                Flexible(
                                  child: Text(_s(ad['text']), maxLines: 2, overflow: TextOverflow.ellipsis, style: kText(13, color: K.stone500, height: 1.35)),
                                ),
                              ]),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  );
                },
              ),
            );
          }),
        ),
        if (adverts.length > 1) ...[
          const SizedBox(height: 10),
          Semantics(
            label: 'Advert ${_index + 1} of ${adverts.length}',
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < adverts.length; i++)
                  GestureDetector(
                    onTap: () => reduceMotion(context)
                        ? _pages.jumpToPage(i)
                        : _pages.animateToPage(i, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                      width: i == _index ? 22 : 8,
                      height: 8,
                      decoration: BoxDecoration(color: i == _index ? K.brown700 : K.stone300, borderRadius: BorderRadius.circular(99)),
                    ),
                  ),
              ],
            ),
          ),
        ],
        // "Advertise here": anyone can pay to take a turn in this hero (the server's weekly price).
        TextButton.icon(
          key: Key('advertise-link-${widget.service}'),
          onPressed: () => MarketNav.advertise(context, service: widget.service),
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: K.brown600),
          icon: const Icon(Icons.campaign_outlined, size: 16),
          label: Text(
            _weekPrice > 0 ? 'Advertise here · ${formatRwf(_weekPrice)} a week' : 'Advertise here',
            style: kText(12, weight: FontWeight.w800, color: K.brown600),
          ),
        ),
      ],
    );
  }
}

/// One button of [HeroActions].
typedef HeroAction = ({IconData icon, String label, VoidCallback onTap, bool main});

/// The buttons under a service's search (the website's HeroActions): all on
/// one line, scrolling sideways when they don't fit.
class HeroActions extends StatelessWidget {
  const HeroActions({super.key, required this.actions});
  final List<HeroAction> actions;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(children: [
          for (final (i, a) in actions.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Material(
              color: a.main ? K.strong : K.surface,
              shape: StadiumBorder(side: a.main ? BorderSide.none : BorderSide(color: K.brown200)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: a.onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(a.icon, size: 17, color: a.main ? K.onStrong : K.gray900),
                    const SizedBox(width: 6),
                    Text(a.label, style: kText(13, weight: FontWeight.w800, color: a.main ? K.onStrong : K.gray900)),
                  ]),
                ),
              ),
            ),
          ],
        ]),
      );
}
