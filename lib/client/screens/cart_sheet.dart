import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../client_theme.dart';
import '../customer_api.dart';
import '../../ui/vendor_types.dart';
import '../market_models.dart';
import '../market_nav.dart';
import '../market_state.dart';
import '../models.dart';
import '../widgets/cards.dart';
import '../widgets/market_ui.dart';

/// Adds a dish, asking "Start a new basket?" when the basket holds another
/// kitchen's dishes (the website's vendor-conflict modal). True when added.
Future<bool> addDishToCart(BuildContext context, MenuDish dish, KitchenRef kitchen, {int quantity = 1, bool announce = true}) async {
  final cart = context.read<Cart>();
  if (cart.add(dish, kitchen, quantity: quantity) == AddResult.added) {
    if (announce && context.mounted) showMarketSnack(context, '${dish.name} added to cart');
    return true;
  }
  final current = cart.vendor?.name ?? 'another kitchen';
  final replace = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      backgroundColor: K.surface,
      title: Text('Start a new basket?', style: kText(18, weight: w900)),
      content: Text(
        'Your basket already contains items from $current. Do you want to clear your current basket and start fresh with items from ${kitchen.name}?',
        style: kText(13, color: K.stone600, height: 1.5),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text('Keep Current', style: kText(13, weight: FontWeight.w700, color: K.stone600))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: K.fillBrown700),
          onPressed: () => Navigator.pop(dialog, true),
          child: Text('Start New Basket', style: kText(13, weight: FontWeight.w700, color: Colors.white)),
        ),
      ],
    ),
  );
  if (replace == true) {
    cart.replaceWith();
    if (announce && context.mounted) showMarketSnack(context, '${dish.name} added to cart');
    return true;
  }
  cart.cancelConflict();
  return false;
}

/// The basket (the website's CartDrawer): when the order comes, the dishes
/// with quantities, the totals and "Proceed to Checkout".
Future<void> showCartSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: K.tone(const Color(0xFFFAF7F4)),
      showDragHandle: true,
      builder: (_) => const FractionallySizedBox(heightFactor: 0.92, child: _CartBody()),
    );

class _CartBody extends StatelessWidget {
  const _CartBody();

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<Cart>();
    final media = context.read<CustomerApi>().media;
    final rules = cart.rules;
    final problem = cart.ruleProblem;
    final advanceOnly = rules != null && !rules.orderNow;

    final grocery = cart.service == 'grocery';
    String unit(int n) => grocery ? (n == 1 ? 'item' : 'items') : (n == 1 ? 'dish' : 'dishes');
    // Food and Groceries are separate baskets, checked out separately.
    final tabs = cart.countOf('grocery') > 0 || grocery
        ? Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'food', label: Text(cart.countOf('food') > 0 ? 'Food (${cart.countOf('food')})' : 'Food')),
                ButtonSegment(value: 'grocery', label: Text(cart.countOf('grocery') > 0 ? 'Groceries (${cart.countOf('grocery')})' : 'Groceries')),
              ],
              selected: {cart.service},
              onSelectionChanged: (value) => cart.showBasket(value.first),
            ),
          )
        : const SizedBox.shrink();

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Your basket', style: kDisplay(28)),
            const SizedBox(height: 2),
            Text(
              cart.syncing ? 'Syncing basket with your account…' : '${cart.itemCount} ${unit(cart.itemCount)}${cart.vendor != null ? ' from ${cart.vendor!.name}' : ''}',
              style: kText(13, color: K.stone500),
            ),
          ]),
        ),
        if (cart.lines.isNotEmpty)
          IconButton(tooltip: trn('Clear basket'), onPressed: cart.clear, icon: Icon(Icons.delete_outline_rounded, color: K.rose600)),
        IconButton(
          tooltip: trn('Close'),
          onPressed: () => Navigator.pop(context),
          style: IconButton.styleFrom(backgroundColor: K.stone100, fixedSize: const Size(36, 36), minimumSize: const Size(36, 36)),
          icon: Icon(Icons.close_rounded, size: 18, color: K.stone700),
        ),
      ]),
    );

    if (cart.lines.isEmpty) {
      return Column(children: [
        header,
        tabs,
        Expanded(
          child: ListView(padding: const EdgeInsets.all(20), children: [
            EmptyCard(
              icon: grocery ? Icons.shopping_basket_outlined : Icons.shopping_bag_outlined,
              title: grocery ? 'Your grocery basket is empty' : 'Your basket is empty',
              message: grocery
                  ? 'Find fresh food and everyday groceries from shops near you.'
                  : "Discover delicious dishes prepared by Kigali's home cooks, bakers, and restaurants.",
              actionLabel: grocery ? 'Explore grocery shops' : 'Explore kitchens',
              onAction: () => Navigator.pop(context),
            ),
          ]),
        ),
      ]);
    }

    return Column(children: [
      header,
      tabs,
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          if (cart.error != null) ...[
            GestureDetector(onTap: cart.clearError, child: Notice(cart.error!, icon: Icons.error_outline)),
            const SizedBox(height: 10),
          ],
          // When the order comes.
          Panel(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const FieldLabel('Delivery timing'),
              if (advanceOnly) ...[
                Notice('${vendorTypeOf(rules.vendorType).label} kitchens take advance orders only — order at least ${formatLead(rules.minLeadMinutes)} ahead.', tone: NoticeTone.warning),
                const SizedBox(height: 8),
              ],
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: K.dark ? K.page : K.stone100, borderRadius: BorderRadius.circular(13)),
                child: Row(children: [
                  if (!advanceOnly) Expanded(child: _TimingChip(label: 'Order now', icon: Icons.bolt_rounded, active: cart.orderType == 'immediate', onTap: () => cart.setOrderType('immediate'))),
                  Expanded(
                    child: _TimingChip(label: 'Schedule', icon: Icons.calendar_month_outlined, active: cart.orderType == 'scheduled', onTap: () => cart.setOrderType('scheduled')),
                  ),
                ]),
              ),
              if (cart.orderType == 'scheduled') ...[
                const SizedBox(height: 10),
                if (cart.days.isEmpty)
                  const Notice('This kitchen has no free time slots in its booking window right now.', tone: NoticeTone.warning)
                else
                  Row(children: [
                    Expanded(
                      child: _Picker(
                        value: cart.days.any((d) => d.value == cart.scheduledDate) ? cart.scheduledDate : cart.days.first.value,
                        items: {for (final d in cart.days) d.value: d.label},
                        onChanged: (v) => cart.setSchedule(day: v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Picker(
                        value: cart.slots.contains(cart.scheduledTime) ? cart.scheduledTime : (cart.slots.isEmpty ? null : cart.slots.first),
                        items: {for (final s in cart.slots) s: s},
                        onChanged: (v) => cart.setSchedule(time: v),
                      ),
                    ),
                  ]),
              ],
              if (cart.orderType == 'preorder' && cart.preorder != null) ...[
                const SizedBox(height: 10),
                Notice(
                  '${cart.preorder!.text}\nOrder before ${formatScheduledFor(cart.preorder!.cutoffAt)} · Arrives by ${formatScheduledFor(cart.preorder!.deliveryAt)}',
                  tone: NoticeTone.brand,
                  icon: Icons.restaurant_menu,
                ),
                TextButton(
                  onPressed: () => cart.setOrderType('immediate'),
                  child: Text('Cancel pre-order (switch to immediate)', style: kText(12, weight: FontWeight.w700, color: K.brown700)),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 12),
          for (final line in cart.lines) _LineTile(line: line, media: media),
        ]),
      ),
      // Totals and checkout.
      Container(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(color: K.surface, border: Border(top: BorderSide(color: K.stone200, width: 0.6))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          MoneyRow('Subtotal', rwf(cart.subtotal)),
          MoneyRow(cart.feeLabel, cart.feeValue),
          MoneyRow('Total', rwf(cart.total), strong: true),
          if (problem != null) ...[const SizedBox(height: 8), Notice(problem, tone: NoticeTone.warning)],
          const SizedBox(height: 10),
          GradientButton(
            label: 'Go to checkout',
            onTap: cart.syncing || problem != null
                ? null
                : () {
                    Navigator.pop(context);
                    MarketNav.checkout(context);
                  },
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: Text('Keep browsing', style: kText(14, weight: FontWeight.w700, color: K.brown600))),
        ]),
      ),
    ]);
  }
}

class _TimingChip extends StatelessWidget {
  const _TimingChip({required this.label, required this.icon, required this.active, required this.onTap});

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: active,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(color: active ? K.surface : Colors.transparent, borderRadius: BorderRadius.circular(10), boxShadow: active && !K.dark ? K.shadowSm : null),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 16, color: active ? K.brown700 : K.stone500),
                const SizedBox(width: 6),
                Flexible(child: Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: kText(13.5, weight: FontWeight.w700, color: active ? K.gray900 : K.stone500))),
              ]),
            ),
          ),
        ),
      );
}

class _Picker extends StatelessWidget {
  const _Picker({required this.value, required this.items, required this.onChanged});

  final String? value;
  final Map<String, String> items;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: marketInput(''),
        style: kText(13, weight: FontWeight.w700),
        items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
        onChanged: (v) => v == null ? null : onChanged(v),
      );
}

class _LineTile extends StatelessWidget {
  const _LineTile({required this.line, required this.media});

  final CartLine line;
  final String? Function(String) media;

  @override
  Widget build(BuildContext context) {
    final cart = context.read<Cart>();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          SizedBox(width: 68, child: NetImage(url: media(line.image), aspect: 1, radius: BorderRadius.circular(14))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(line.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: kText(13.5, weight: w900)),
              if (!line.isAvailable) Text('Sold out now', style: kText(11, weight: FontWeight.w700, color: K.red500)),
              const SizedBox(height: 4),
              Text(rwf(line.price * line.quantity), style: kText(14, weight: w900, color: K.brown750).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
              if (line.regularPrice != null)
                Text(rwf(line.regularPrice! * line.quantity), style: kText(11, color: K.stone400).copyWith(decoration: TextDecoration.lineThrough)),
              // Groceries: what the shop does if it runs out.
              if (line.isProduct && line.substitution != null)
                PopupMenuButton<String>(
                  tooltip: trn('If ${line.name} runs out'),
                  initialValue: line.substitution,
                  onSelected: (value) => cart.setSubstitution(line.dishId, value),
                  itemBuilder: (_) => [
                    for (final entry in _substitutionText.entries) PopupMenuItem(value: entry.key, child: Text(entry.value)),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text('If out: ${_substitutionText[line.substitution] ?? _substitutionText['similar']}', style: kText(11, color: K.stone500))),
                      Icon(Icons.arrow_drop_down_rounded, size: 18, color: K.brown700),
                    ]),
                  ),
                ),
            ]),
          ),
          QuantityStepper(
            value: line.quantity,
            label: line.name,
            display: measureUnits.contains(line.unit) ? line.amountLabel : null,
            onChanged: (q) => cart.setQuantity(line.dishId, q),
          ),
        ]),
      ),
    );
  }
}

/// What the shop does if a grocery runs out (the customer picks one).
const _substitutionText = {
  'similar': 'replace with something similar',
  'ask': 'ask me first',
  'none': "don't replace, refund me",
};
