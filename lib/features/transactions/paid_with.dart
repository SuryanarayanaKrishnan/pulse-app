import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/card_choice.dart';
import '../../core/source/payment_source_provider.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/card_util.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart' show cashAccountKey;
import '../wallet/add_sheets.dart' show AddCardSheet;

/// "AED 1.20 back" for a purchase on [card]; null when it earns nothing, or
/// when it is not a purchase (a transfer to [merchant], cash out, savings).
String? cashbackLine(
  CreditCard card,
  SpendCategory category,
  double amount, {
  String? merchant,
}) {
  if (amount <= 0 || category.isIncome) return null;
  if (!isCardPurchase(category: category.id, merchant: merchant)) return null;
  final r = rewardFor(card, category, amount);
  if (r < 0.01) return null;
  return 'AED ${r.toStringAsFixed(2)} back';
}

/// The name of the card or account [id] for a "Paid with" row, by the one
/// resolver (#512). Null or an unknown id reads Cash, the form's default.
String paidWithLabel(WidgetRef ref, String? id) {
  final s = ref.watch(paymentSourcesProvider).account(id);
  return s.unknown ? 'Cash' : s.label;
}

/// The card or account a payment came from, by its id, falling back to the
/// label captured with the payment. Null when neither names anything real.
String? knownPaidWithLabel(WidgetRef ref, String id, String fallback) {
  final s = ref.watch(paymentSourcesProvider).account(id, captured: fallback);
  return s.unknown ? null : s.label;
}

/// A card's name with its last four digits, by the one naming rule.
String cardLabel(CreditCard c) => cardLabelOf(c);

/// Which card or account a payment was made with. Optional wherever it is
/// shown: the payment is saved and counted either way. Pops with the chosen
/// account id ([cashAccountKey] for cash), or null when dismissed.
///
/// [amount] and [category] show what each card earns on it, so the choice
/// is also the cashback answer.
Future<String?> pickPaidWith(
  BuildContext context, {
  String? current,
  double? amount,
  SpendCategory? category,
  String? merchant,
  int count = 1,
}) => showPulseSheet<String>(
  context,
  builder: (_) => PaidWithSheet(
    current: current,
    amount: amount,
    category: category,
    merchant: merchant,
    count: count,
  ),
);

class PaidWithSheet extends ConsumerWidget {
  const PaidWithSheet({
    super.key,
    this.current,
    this.amount,
    this.category,
    this.merchant,
    this.count = 1,
  });
  final String? current;
  final double? amount;
  final SpendCategory? category;

  /// Who it was paid to, when known: a transfer earns no cashback.
  final String? merchant;

  /// How many payments the choice is for (bulk).
  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
    final banks = [
      for (final b
          in ref.watch(bankAccountsProvider).value ?? const <BankAccount>[])
        if (b.kind != BankAccountKind.cash) b,
    ];
    Widget tick(String id) => current == id
        ? Icon(Icons.check_rounded, color: c.accent)
        : const SizedBox.shrink();
    final amt = amount, cat = category;
    // A transfer or cash out: cards stay in the list (it may have gone out
    // on one), but none is presented as earning anything.
    final purchase = isCardPurchase(category: cat?.id, merchant: merchant);
    return SheetScaffold(
      title: count > 1 ? 'Paid with, for $count payments' : 'Paid with',
      subtitle: purchase
          ? 'Optional. Pick the card to count its cashback.'
          : 'Optional. Pick where the money came from.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            padding: EdgeInsets.zero,
            indent: ListRow.leadingInset,
            children: [
              for (final card in cards)
                ListRow(
                  key: Key('paid_with_${card.id}'),
                  leading: IconWell(Icons.credit_card_rounded, color: c.calm),
                  title: cardLabel(card),
                  subtitle: amt == null || cat == null || !purchase
                      ? null
                      : cashbackLine(card, cat, amt) ?? 'No cashback on this',
                  trailing: tick(card.id),
                  onTap: () => Navigator.of(context).pop(card.id),
                ),
              for (final b in banks)
                ListRow(
                  key: Key('paid_with_${b.id}'),
                  leading: IconWell(
                    Icons.account_balance_outlined,
                    color: c.calm,
                  ),
                  title: sourceBankName(bank: b.bank, name: b.name),
                  subtitle: b.last4 == null ? null : '••${b.last4}',
                  trailing: tick(b.id),
                  onTap: () => Navigator.of(context).pop(b.id),
                ),
              ListRow(
                key: const Key('paid_with_cash'),
                leading: IconWell(Icons.payments_outlined, color: c.calm),
                title: 'Cash',
                trailing: tick(cashAccountKey),
                onTap: () => Navigator.of(context).pop(cashAccountKey),
              ),
              ListRow(
                key: const Key('paid_with_add_card'),
                leading: IconWell(Icons.add_card_outlined, color: c.accent),
                title: 'Add a card',
                subtitle: cards.isEmpty && purchase
                    ? 'Add yours once and Pulse counts its cashback'
                    : null,
                chevron: true,
                onTap: () async {
                  final before = {for (final k in cards) k.id};
                  await showPulseSheet<void>(
                    context,
                    builder: (_) => const AddCardSheet(),
                  );
                  ref.invalidate(myCardsProvider);
                  final now = await ref.read(myCardsProvider.future);
                  final added = [
                    for (final k in now)
                      if (!before.contains(k.id)) k,
                  ];
                  // The card just added is the answer.
                  if (added.length == 1 && context.mounted) {
                    Navigator.of(context).pop(added.single.id);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
        ],
      ),
    );
  }
}

/// The card Type-it preselects, named in the row so it is never silent
/// (#427): the card last used for a spend, else the best cashback card
/// for [category] at a typical amount, else null (Cash, honestly shown).
/// Only owned cards count; a last-used id that is no longer a card is
/// ignored rather than resurrected. Never a card for a transfer or cash out
/// ([merchant], [category]): it did not leave a card unless you say so.
String? preselectedPaidWith(
  List<CreditCard> cards,
  List<Transaction> transactions,
  SpendCategory category, {
  String? merchant,
}) {
  if (!isCardPurchase(category: category.id, merchant: merchant)) return null;
  final owned = [
    for (final c in cards)
      if (c.owned) c,
  ];
  if (owned.isEmpty) return null;
  final ids = {for (final c in owned) c.id};
  final spends = [
    for (final t in transactions)
      if (!t.isIncome && ids.contains(t.cardId)) t,
  ]..sort((a, b) => b.date.compareTo(a.date));
  if (spends.isNotEmpty) return spends.first.cardId;
  var best = owned.first;
  var bestReward = rewardFor(best, category, 100);
  for (final c in owned.skip(1)) {
    final r = rewardFor(c, category, 100);
    if (r > bestReward) {
      best = c;
      bestReward = r;
    }
  }
  return best.id;
}
