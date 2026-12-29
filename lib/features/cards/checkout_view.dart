import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/card_choice.dart';
import '../../core/engine/which_card.dart';
import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/card_combos.dart';
import '../../data/cap_providers.dart';
import '../../data/cap_snapshot.dart' show CapSnapshot;
import '../../data/card_util.dart' show formatRate;
import '../../data/models.dart';
import '../../data/providers.dart';
import 'card_widgets.dart' show cardName, recommendableCategories;
import 'freshness_line.dart';

/// The chains the user's own cards can run: every counted chain of the
/// bundled combos, matched to held cards inside the engine.
final checkoutChainsProvider = Provider<List<ChainSpec>>((ref) {
  final combos = ref.watch(cardCombosProvider).value ?? const <CardCombo>[];
  return [for (final c in combos) ...c.chains];
});

/// The answer "Which card should I use?" opens with for [category], before
/// anything is typed (wallet or online, AED 100). The row on Home and Cards
/// shows this, so its line and the sheet always name the same card: a
/// chain reads as the card you pay with, paid off with the other one
/// ("Tabby, paid with SIB").
({
  String cardId,
  String issuer,
  String label,
  double ratePct,
  bool hitsCap,

  /// Fils still to spend before the pick earns anything this month; null when
  /// it earns already or will.
  int? minLeftMinor,
})?
checkoutPreview({
  required CapSnapshot snap,
  required List<ChainSpec> chains,
  required List<CreditCard> cards,
  required String category,
}) {
  if (snap.held.isEmpty) return null;
  final best = adviseCheckout(
    held: snap.held,
    statuses: snap.cards,
    category: category,
    chains: chains,
  ).best;
  if (best == null) return null;
  final spend = _display(cards, best.cardId);
  final name = spend == null ? best.title : cardName(spend);
  final leg = best.chain;
  final repay = leg == null ? null : _display(cards, leg.repayCardId);
  return (
    cardId: best.cardId,
    issuer: spend?.issuer ?? best.title,
    // A chain names both issuers so it fits one line: "Tabby, paid with SIB".
    label: leg == null
        ? name
        : '${spend?.issuer ?? best.title}, paid with '
              '${repay?.issuer ?? leg.repayTitle}',
    ratePct: best.ratePct,
    hitsCap: best.hitsCap,
    minLeftMinor: best.minLeftMinor,
  );
}

/// "Which card should I use?" at the till: where you are paying, how much,
/// how you pay, and one answer from your own cards after this month's caps.
class CheckoutView extends ConsumerStatefulWidget {
  const CheckoutView({
    super.key,
    this.merchant,
    this.amount,
    this.channel = PayChannel.wallet,
    this.category,
  });

  /// The category to answer first (a SpendCategory id), e.g. from Home.
  final String? category;

  /// Pre-filled from a shortcut link.
  final String? merchant;
  final double? amount;
  final PayChannel channel;

  @override
  ConsumerState<CheckoutView> createState() => _CheckoutViewState();
}

class _CheckoutViewState extends ConsumerState<CheckoutView> {
  late final _where = TextEditingController(text: widget.merchant ?? '');
  late final _amount = TextEditingController(
    text: widget.amount == null
        ? ''
        : widget.amount!.toStringAsFixed(
            widget.amount! == widget.amount!.roundToDouble() ? 0 : 2,
          ),
  );
  late PayChannel _channel = widget.channel;
  late String? _category =
      recommendableCategories.any((x) => x.id == widget.category)
      ? widget.category
      : 'groceries';

  @override
  void dispose() {
    _where.dispose();
    _amount.dispose();
    super.dispose();
  }

  MerchantChoice? get _merchant =>
      _where.text.trim().isEmpty ? null : resolveMerchant(_where.text);

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final snap = ref.watch(capSnapshotProvider).value;
    final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
    final chains = ref.watch(checkoutChainsProvider);
    final typed = _where.text.trim();
    final merchant = _merchant;
    final category = merchant?.category ?? (typed.isEmpty ? _category : null);
    final amount = Money.parseTyped(_amount.text);
    final suggestions = typed.isEmpty || merchant != null
        ? const <MerchantChoice>[]
        : searchMerchants(typed, limit: 4);

    // "Bank transfer to India", "ATM": nothing to suggest a card for.
    final purchase = isCardPurchase(category: category, merchant: typed);
    CheckoutAdvice? advice;
    if (purchase && snap != null && snap.held.isNotEmpty) {
      advice = adviseCheckout(
        held: snap.held,
        statuses: snap.cards,
        category: category ?? 'other',
        merchant: merchant?.name,
        amountMinor: amount == null ? 0 : (amount * 100).round(),
        channel: _channel,
        chains: chains,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('checkout_where'),
          controller: _where,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Where are you paying? e.g. Carrefour',
            prefixIcon: Icon(Icons.search_rounded),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final s in suggestions)
                Pill(s.name, onTap: () => setState(() => _where.text = s.name)),
            ],
          ),
        ],
        if (typed.isEmpty) ...[
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final x in recommendableCategories)
                Pill(
                  x.label,
                  selected: x.id == _category,
                  onTap: () => setState(() => _category = x.id),
                ),
            ],
          ),
        ] else if (merchant != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            '${merchant.name} counts as ${_label(merchant.category)}',
            style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
          ),
        ] else if (suggestions.isEmpty) ...[
          const SizedBox(height: Space.sm),
          Text(
            'Not a merchant we know yet. Pick a category instead.',
            style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final x in recommendableCategories)
                Pill(
                  x.label,
                  selected: x.id == _category,
                  onTap: () => setState(() {
                    _category = x.id;
                    _where.clear();
                  }),
                ),
            ],
          ),
        ],
        const SizedBox(height: Space.lg),
        TextField(
          key: const Key('checkout_amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          style: PulseTheme.amount(c.textPrimary),
          decoration: const InputDecoration(
            hintText: 'Amount in AED (optional)',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.md),
        Segmented<PayChannel>(
          segments: const {
            PayChannel.wallet: 'Apple / Google Pay, online',
            PayChannel.card: 'Card in store',
          },
          value: _channel,
          onChanged: (v) => setState(() => _channel = v),
        ),
        const SizedBox(height: Space.xl),
        if (!purchase)
          Text(
            'That is money moving, not a purchase, so there is no best card '
            'or cashback for it.',
            key: const Key('checkout_not_purchase'),
            style: context.tt.bodyMedium,
          )
        else if (advice == null || advice.best == null)
          _NoCards(loading: snap == null)
        else
          AnimatedSwitcher(
            duration: Motion.base,
            child: _Answer(
              key: ValueKey(
                '${advice.best!.cardId}-${advice.best!.valueMinor}-'
                '${advice.options.length}-$_channel',
              ),
              advice: advice,
              cards: cards,
            ),
          ),
      ],
    );
  }
}

String _label(String slug) {
  for (final x in recommendableCategories) {
    if (x.id == slug) return x.label.toLowerCase();
  }
  return slug.replaceAll('_', ' ');
}

class _NoCards extends StatelessWidget {
  const _NoCards({required this.loading});
  final bool loading;
  @override
  Widget build(BuildContext context) => loading
      ? const SizedBox(height: 80)
      : Text('Add your cards to get an answer.', style: context.tt.bodyMedium);
}

CreditCard? _display(List<CreditCard> cards, String id) {
  for (final c in cards) {
    if (c.id == id) return c;
  }
  return null;
}

/// A card's name as the Cards tab shows it, else the engine's [fallback].
String _name(List<CreditCard> cards, String id, String fallback) {
  final c = _display(cards, id);
  return c == null ? fallback : cardName(c);
}

String _aed(int minor) => Money.aed(minor / 100, decimals: minor % 100 != 0);

class _Answer extends StatelessWidget {
  const _Answer({super.key, required this.advice, required this.cards});
  final CheckoutAdvice advice;
  final List<CreditCard> cards;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final best = advice.best!;
    final shown = _display(cards, best.cardId);
    final per100 = advice.amountAssumed;
    return Column(
      key: const Key('checkout_answer'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (shown != null) ...[
              SizedBox(
                width: 56,
                child: CreditCardVisual(card: shown, compact: true),
              ),
              const SizedBox(width: Space.md),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    best.minShort ? 'Only if you reach its minimum' : 'Use',
                    key: const Key('checkout_best_label'),
                    style: context.tt.labelMedium!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  Text(
                    shown == null ? best.title : cardName(shown),
                    key: const Key('checkout_best_name'),
                    style: context.tt.titleMedium,
                  ),
                ],
              ),
            ),
            Text(
              formatRate(best.ratePct),
              style: PulseTheme.amount(
                best.minShort ? c.textTertiary : c.accent,
                size: 24,
                weight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.sm),
        Text(best.reason, style: context.tt.bodyMedium),
        const SizedBox(height: Space.sm),
        Text(
          '${best.minShort ? 'Past its minimum it earns' : 'Earns'} about '
          '${_aed(best.valueMinor)} on '
          '${per100 ? 'every AED 100' : _aed(advice.amountMinor)}',
          key: const Key('checkout_earns'),
          style: context.tt.bodyMedium!.copyWith(color: c.textPrimary),
        ),
        if (shown?.catalogId != null)
          FreshnessLine.forCatalogId(
            shown!.catalogId,
            padding: const EdgeInsets.only(top: Space.xs),
          ),
        if (best.caveat != null) ...[
          const SizedBox(height: Space.xs),
          Text(
            best.caveat!,
            style: context.tt.bodySmall!.copyWith(color: c.warning),
          ),
        ],
        if (best.chain != null) _ChainSteps(best, cards: cards),
        if (advice.others.isNotEmpty) ...[
          const SizedBox(height: Space.lg),
          const Hairline(),
          for (final o in advice.others.take(3))
            ListRow(
              dense: true,
              title: o.isChain
                  ? '${_name(cards, o.cardId, o.title)}, repaid by '
                        '${_name(cards, o.chain!.repayCardId, o.chain!.repayTitle)}'
                  : _name(cards, o.cardId, o.title),
              subtitle: o.reason,
              trailing: Text(
                formatRate(o.ratePct),
                style: PulseTheme.amount(
                  o.minShort ? c.textTertiary : c.textSecondary,
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// The two steps of a chain, in the order you do them, and how sure we are.
class _ChainSteps extends StatelessWidget {
  const _ChainSteps(this.option, {required this.cards});
  final CheckoutOption option;
  final List<CreditCard> cards;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final leg = option.chain!;
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: SurfaceCard(
        key: const Key('checkout_chain'),
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Two steps', style: context.tt.labelMedium),
            const SizedBox(height: Space.xs),
            Text(
              '1. Pay with ${_name(cards, option.cardId, option.title)}.',
              style: context.tt.bodyMedium,
            ),
            Text(
              '2. Repay ${_aed(leg.repayAmountMinor)} of its bill with '
              '${_name(cards, leg.repayCardId, leg.repayTitle)}, through Apple Pay or Google Pay. It earns '
              '${_aed(leg.earnedMinor)} and costs ${_aed(leg.feeMinor)} in fees.',
              style: context.tt.bodyMedium,
            ),
            if (leg.confidenceLabel.isNotEmpty) ...[
              const SizedBox(height: Space.xs),
              Text(
                '${leg.confidenceLabel}.',
                style: context.tt.bodySmall!.copyWith(color: c.warning),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The bottom-sheet version, opened from Home and the Cards tab.
class CheckoutSheet extends StatelessWidget {
  const CheckoutSheet({super.key});
  @override
  Widget build(BuildContext context) => const SheetScaffold(
    title: 'Which card should I use?',
    subtitle: "From your cards, after this month's caps",
    child: CheckoutView(),
  );
}

/// Full-screen version, the target of `pulse://which-card` links from an
/// iOS Shortcut or an Android launcher shortcut.
class WhichCardScreen extends ConsumerWidget {
  const WhichCardScreen({super.key, this.params = const {}});
  final Map<String, String> params;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: const Text('Which card should I use?'),
      leading: IconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
        onPressed: () => context.popOrHome(Routes.cards),
      ),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          Space.gutter,
          Space.sm,
          Space.gutter,
          Space.xxxl,
        ),
        children: [
          CheckoutView(
            merchant: params['merchant'],
            amount: double.tryParse(params['amount'] ?? ''),
            channel: params['channel'] == 'card'
                ? PayChannel.card
                : PayChannel.wallet,
            category: params['category'],
          ),
        ],
      ),
    ),
  );
}
