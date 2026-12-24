import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/source/payment_source_provider.dart';
import '../cards/digit_widgets.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart' show toDubaiDate;
import '../../core/engine/pay_cycle.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/engine/dates.dart' show CalDate;
import '../../core/widgets/bank_mark.dart';
import '../../core/widgets/widgets.dart';
import '../../data/cap_providers.dart';
import '../../data/card_face_summary.dart';
import '../../household/household_providers.dart' show jointDataProvider;
import '../../data/capture_health.dart';
import '../../data/card_ranking.dart';
import '../../data/models.dart';
import '../../core/utils/app_clock.dart';
import '../../data/providers.dart';
import '../cards/card_value_widgets.dart';
import '../cards/card_widgets.dart';
import '../cards/mark_paid_sheet.dart';
import '../cards/freshness_line.dart';
import '../cards/benefits_wallet_section.dart';
import '../transactions/tx_detail_sheet.dart';
import '../transactions/tx_tile.dart';
import 'wallet_detail.dart';
import 'add_sheets.dart'
    show EditAccountSheet, EditCardSheet, editAccountRemoved, editCardRemoved;

/// Three small figures side by side.
class FigureRow extends StatelessWidget {
  const FigureRow(this.items, {super.key});
  final List<(String, String, Color?)> items;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (label, value, color) in items)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: context.tt.bodySmall),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      style: PulseTheme.amount(color ?? c.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// In the current budget month: payday to payday, or the calendar month.
bool _thisMonth(Transaction t, int payday) {
  return payCycleOn(
    toDubaiDate(AppClock.now()),
    payday,
  ).contains(toDubaiDate(t.date));
}

bool _spend(Transaction t) =>
    !t.isIncome && !t.excluded && !t.category.isTransfer;

/// Category totals as rows with a share meter.
class SpendByCategory extends StatelessWidget {
  const SpendByCategory(this.txs, {super.key});
  final List<Transaction> txs;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final by = <SpendCategory, double>{};
    for (final t in txs) {
      by[t.category] = (by[t.category] ?? 0) + t.amount;
    }
    final total = by.values.fold<double>(0, (a, b) => a + b);
    final rows = by.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (rows.isEmpty) {
      return Padding(
        padding: screenPad,
        child: Text('No spending this month.', style: context.tt.bodyMedium),
      );
    }
    return RowGroup(
      indent: ListRow.leadingInset,
      children: [
        for (final e in rows.take(6))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.sm + 2),
            child: Row(
              children: [
                CategoryIcon.well(e.key),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              e.key.label,
                              style: context.tt.bodyLarge,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            Money.aed(e.value, decimals: false),
                            style: PulseTheme.amount(c.textPrimary, size: 15),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Meter(value: total == 0 ? 0 : e.value / total),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Card transactions with merchant logos, filterable: everything, spend
/// only, or credits (refunds, cashback, payments received).
class _Recent extends StatefulWidget {
  const _Recent(this.txs, {this.currency});
  final List<Transaction> txs;

  /// An account's own currency (#632): its payments read in it.
  final String? currency;
  @override
  State<_Recent> createState() => _RecentState();
}

class _RecentState extends State<_Recent> {
  CardTxFilter _filter = CardTxFilter.all;
  @override
  Widget build(BuildContext context) {
    final txs = filterCardTxs(widget.txs, _filter);
    if (widget.txs.isEmpty) {
      return Padding(
        padding: screenPad,
        child: Text('Nothing yet.', style: context.tt.bodyMedium),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            0,
            Space.gutter,
            Space.sm,
          ),
          child: Segmented<CardTxFilter>(
            key: const Key('card_tx_filter'),
            segments: const {
              CardTxFilter.all: 'All',
              CardTxFilter.spent: 'Spent',
              CardTxFilter.credits: 'Credits',
            },
            value: _filter,
            onChanged: (v) => setState(() => _filter = v),
          ),
        ),
        if (txs.isEmpty)
          Padding(
            padding: screenPad,
            child: Text(
              'Nothing in this view yet.',
              style: context.tt.bodyMedium,
            ),
          )
        else
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              for (final t in txs.take(10))
                TxTile(
                  t,
                  inCurrency: widget.currency,
                  onTap: () => showPulseSheet<void>(
                    context,
                    builder: (_) => TxDetailSheet(tx: t),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// Everything about one card, below its face in the detail pager.
class CardDetailBody extends ConsumerWidget {
  const CardDetailBody(this.card, {super.key});
  final CreditCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final txs = (ref.watch(transactionsProvider).value ?? const [])
        .where((t) => t.cardId == card.id)
        .toList();
    final payday = ref.watch(payCycleProvider).value?.payday ?? 1;
    final month = txs.where((t) => _thisMonth(t, payday) && _spend(t)).toList();
    final earned = earnedOn(card, month);
    final now = AppClock.now();
    final review = ref
        .watch(monthReviewProvider(CalDate(now.year, now.month, 1)))
        .value;
    final missedMinor = missedOnCardMinor([
      for (final m in review?.missed ?? const [])
        (cardId: m.cardId, missedMinor: m.missedMinor),
    ], card.id);
    final u = card.utilisation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FigureRow([
          ('Balance', Money.aed(card.balance, decimals: false), null),
          (
            'Utilisation',
            '${(u * 100).round()}%',
            u > 0.5 ? c.negative : (u > 0.3 ? c.warning : null),
          ),
          (
            'Earned this month',
            Money.aed(earned),
            earned > 0 ? c.positive : null,
          ),
        ]),
        const SectionHeader('Bill & statement'),
        PaymentDetails(card, onMarkPaid: () => showMarkPaid(context, card)),
        const SectionHeader('Cashback'),
        RewardRules(card),
        if (missedMinor > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              0,
              Space.gutter,
              Space.sm,
            ),
            child: Text(
              'AED ${(missedMinor / 100).toStringAsFixed(0)} left on the '
              'table this month — a better card in your wallet would have '
              'earned more on some spends.',
              key: const Key('card_cashback_missed'),
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: c.warning),
            ),
          ),
        BenefitsWalletSection(
          cardKeys: {card.id, ?card.catalogId},
          cardLabel: cardSourceName(card),
        ),
        CardValueSection(card.id),
        const SectionHeader('Transactions'),
        _Recent(txs),
        const SectionHeader('Spend this month'),
        SpendByCategory(month),
        CaptureHealthRow(
          capture: evaluateCaptureHealth(
            txs: txs,
            now: DateTime.now(),
            issuer: card.issuer,
          ),
        ),
        FreshnessLine.forCatalogId(card.catalogId),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            if (card.last4 == '----')
              ListRow(
                leading: IconWell(Icons.pin_outlined, color: c.calm),
                title: 'Add the last four digits',
                subtitle: 'So bank alerts land on this card',
                chevron: true,
                onTap: () => showAddDigits(context, card.id),
              ),
            ListRow(
              key: const Key('edit_card_details'),
              leading: IconWell(Icons.tune_rounded, color: c.accent),
              title: 'Edit details',
              subtitle: 'Name, limit, statement day, due day, last 4 digits',
              chevron: true,
              onTap: () async {
                final navigator = Navigator.of(context);
                final result = await showPulseSheet<String>(
                  context,
                  builder: (_) => EditCardSheet(card: card),
                );
                // The card is gone: its page closes too.
                if (result == editCardRemoved && navigator.mounted) {
                  navigator.maybePop();
                }
              },
            ),
          ],
        ),
        _SharedCapRow(card),
      ],
    );
  }
}

/// Green or amber dot with one plain line about whether this card is still
/// being captured. Nothing is shown while Pulse is still learning the card's
/// normal rhythm, so a rarely used card never raises a false alarm.
class CaptureHealthRow extends StatelessWidget {
  const CaptureHealthRow({super.key, required this.capture});
  final CaptureHealth capture;

  @override
  Widget build(BuildContext context) {
    if (capture.level == CaptureHealthLevel.learning) {
      return const SizedBox.shrink();
    }
    final c = context.pc;
    final warn = capture.needsAttention;
    final color = warn ? c.warning : c.positive;
    final text = warn
        ? capture.hint!
        : 'Capturing normally, last ${capture.source!.label} '
              '${capture.silentDays == 0
                  ? 'today'
                  : capture.silentDays == 1
                  ? 'yesterday'
                  : '${capture.silentDays} days ago'}';
    return Semantics(
      container: true,
      label: warn ? 'Automatic payments need attention. $text' : text,
      child: Padding(
        key: const Key('capture_health_row'),
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Container(
                key: Key(warn ? 'capture_dot_amber' : 'capture_dot_green'),
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: warn ? c.textPrimary : c.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Everything about one account, below its face in the detail pager.
class AccountDetailBody extends ConsumerWidget {
  const AccountDetailBody(this.account, {super.key});
  final BankAccount account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    // By the account's id through the one resolver (#512), never by a
    // name: two accounts at one bank no longer share each other's payments.
    final sources = ref.watch(paymentSourcesProvider);
    final txs = (ref.watch(transactionsProvider).value ?? const [])
        .where((t) => sources.ofTx(t).id == account.id)
        .toList();
    final payday = ref.watch(payCycleProvider).value?.payday ?? 1;
    final month = txs.where((t) => _thisMonth(t, payday) && _spend(t)).toList();
    final net = account.monthNet;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FigureRow([
          // In the account's own currency (#632).
          (
            'In this month',
            Money.fmt(account.monthIn, account.currency, decimals: false),
            null,
          ),
          (
            'Out',
            Money.fmt(account.monthOut, account.currency, decimals: false),
            null,
          ),
          (
            'Net',
            '${net >= 0 ? '+' : '−'}${Money.fmt(net.abs(), account.currency, decimals: false)}',
            net >= 0 ? c.positive : c.negative,
          ),
        ]),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            ListRow(
              key: const Key('edit_account_details'),
              leading: IconWell(Icons.tune_rounded, color: c.accent),
              title: 'Edit details',
              subtitle: 'Bank, kind, last 4 digits',
              chevron: true,
              onTap: () async {
                final navigator = Navigator.of(context);
                final result = await showPulseSheet<String>(
                  context,
                  builder: (_) => EditAccountSheet(account: account),
                );
                if (result == editAccountRemoved && navigator.mounted) {
                  navigator.maybePop();
                }
              },
            ),
          ],
        ),
        const SectionHeader('Spend this month'),
        SpendByCategory(month),
        const SectionHeader('Recent'),
        _Recent(txs, currency: account.currency),
      ],
    );
  }
}

/// Opens the card pager at [index].
Future<void> openCardDetail(
  BuildContext context,
  List<CreditCard> cards,
  int index,
) => openWalletDetail(
  context,
  count: cards.length,
  initial: index,
  // Identity header owns the top band; the face prints none underneath,
  // so the bank logo never sits on the printed issuer name.
  faceBuilder: (_, i) => Stack(
    children: [
      CreditCardVisual(card: cards[i], stackedHeader: true),
      Positioned(
        top: Space.sm + 2,
        left: Space.md,
        right: Space.md,
        child: Row(
          children: [
            BankMark(issuer: cards[i].issuer, size: 34),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    cards[i].issuer,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                      shadows: [Shadow(color: Colors.black45, blurRadius: 3)],
                    ),
                  ),
                  Text(
                    cards[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      height: 1.15,
                      shadows: const [
                        Shadow(color: Colors.black45, blurRadius: 3),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  ),
  heroTag: (i) => 'card-${cards[i].id}',
  title: (i) => cardName(cards[i]),
  sections: (_, i) => [CardDetailBody(cards[i])],
);

/// Opens the account pager at [index].
Future<void> openAccountDetail(
  BuildContext context,
  List<BankAccount> accounts,
  int index,
) => openWalletDetail(
  context,
  count: accounts.length,
  initial: index,
  faceBuilder: (_, i) => AccountCardVisual(account: accounts[i]),
  heroTag: (i) => 'account-${accounts[i].id}',
  title: (i) => accounts[i].label,
  sections: (_, i) => [AccountDetailBody(accounts[i])],
);

/// The partner switch's name; Household > Cards you share quotes it.
const partnerSwitchTitle = 'A household member holds a supplementary';

/// Partnership mode: one cashback cap for a primary card and its
/// supplementary card. Two switches: both cards in this wallet, and a partner
/// in the household who holds the supplementary on their own phone.
class _SharedCapRow extends ConsumerWidget {
  const _SharedCapRow(this.card);
  final CreditCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = card.catalogId;
    if (id == null) return const SizedBox.shrink();
    final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
    final twoHere = cards.where((c) => c.catalogId == id).length >= 2;
    final joint = ref.watch(jointDataProvider).value;
    final hasPartner = joint != null && joint.memberIds.length > 1;
    if (!twoHere && !hasPartner) return const SizedBox.shrink();
    final separate = ref.watch(separateCapCatalogsProvider).value ?? const {};
    final partner = ref.watch(partnerCapCatalogsProvider).value ?? const {};
    final c = context.pc;
    return RowGroup(
      indent: ListRow.leadingInset,
      children: [
        if (twoHere)
          SwitchListTile.adaptive(
            key: const Key('shared_cap_switch'),
            secondary: IconWell(Icons.people_outline_rounded, color: c.calm),
            title: const Text('Share cashback cap with the other card'),
            subtitle: const Text(
              'Both cards\' spend counts toward one cap. Most banks pay '
              'supplementary cashback to the primary account; check your '
              'card\'s terms.',
            ),
            value: !separate.contains(id),
            onChanged: (v) => setCapShared(ref, id, v),
          ),
        if (hasPartner)
          SwitchListTile.adaptive(
            key: const Key('partner_cap_switch'),
            secondary: IconWell(Icons.family_restroom_rounded, color: c.calm),
            title: const Text(partnerSwitchTitle),
            // A card both people use already counts once; this switch is
            // only for a supplementary held on another phone.
            subtitle: const Text(
              'Only if they have their own card on their own phone. If you '
              'both use this same card, leave this off.',
            ),
            value: partner.contains(id),
            onChanged: (v) => setPartnerHolds(ref, id, v),
          ),
      ],
    );
  }
}
