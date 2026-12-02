import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/capture_health_providers.dart' show CaptureDotBadge;

import 'package:intl/intl.dart';

import '../../core/analytics/analytics.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/best_moves.dart';
import '../../data/card_ranking.dart';
import '../../data/card_util.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/local/local_repository.dart';
import '../wallet/add_sheets.dart';
import '../wallet/wallet_sections.dart';
import '../wallet/wallet_stack.dart';
import 'card_value_widgets.dart' show FeeWatchStrip;
import 'card_widgets.dart';
import 'combo_widgets.dart';
import 'credit_capacity.dart';
import 'digit_widgets.dart';
import 'quick_pick_sheet.dart';
import 'tabby_instalments_section.dart';
import 'suggestion_widgets.dart';
import 'card_planner_section.dart';
import '../discover/feature_shortcuts.dart';
import 'welcome_offers_section.dart';
import '../tour/tab_tip.dart';
import '../tour/tour_progress.dart';
import '../coach/coach.dart';

enum _Wallet { cards, accounts }

/// Cards and accounts as a wallet: totals first, then the stack. Tap a card
/// to open it; swipe between cards inside.
class CardsScreen extends ConsumerStatefulWidget {
  const CardsScreen({super.key});
  @override
  ConsumerState<CardsScreen> createState() => _CardsScreenState();
}

class _CardsScreenState extends ConsumerState<CardsScreen> {
  _Wallet _tab = _Wallet.cards;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return CoachHost(
      screen: CoachScreen.cards,
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: c.accent,
            backgroundColor: c.surface,
            onRefresh: () async {
              ref.invalidate(myCardsProvider);
              ref.invalidate(bankAccountsProvider);
              invalidateLedger(ref);
            },
            child: ListView(
              padding: const EdgeInsets.only(bottom: 120),
              children: [
                ScreenHeader(
                  showSettings: true,
                  'Cards',
                  subtitle: 'Your wallet',
                  trailing: [
                    CoachTarget(
                      id: 'add',
                      child: RoundIconButton(
                        icon: Icons.add_rounded,
                        label: 'Add a card or account',
                        onTap: () => showAddMenu(context),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.gutter,
                    0,
                    Space.gutter,
                    Space.lg,
                  ),
                  child: Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      CoachTarget(
                        id: 'which',
                        child: TabTip(
                          tab: TipTab.cards,
                          child: QuickChip(
                            key: const Key('cards-which-button'),
                            icon: Icons.bolt_rounded,
                            label: 'Which card to use',
                            onTap: () => showWhichCard(context, ref),
                          ),
                        ),
                      ),
                      QuickChip(
                        key: const Key('cards-combos-button'),
                        icon: Icons.layers_outlined,
                        label: 'Best combos',
                        badge: ref
                            .watch(newHighValueCombosProvider)
                            .isNotEmpty,
                        onTap: () => showAllCombos(context),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.gutter,
                    0,
                    Space.gutter,
                    Space.lg,
                  ),
                  child: CoachTarget(
                    id: 'switch',
                    child: Segmented<_Wallet>(
                      segments: const {
                        _Wallet.cards: 'Cards',
                        _Wallet.accounts: 'Accounts',
                      },
                      value: _tab,
                      onChanged: (v) => setState(() => _tab = v),
                    ),
                  ),
                ),
                PulseSwitcher(
                  child: _tab == _Wallet.cards
                      ? const _CardsView(key: ValueKey('cards'))
                      : const _AccountsView(key: ValueKey('accounts')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _CardsPane { wallet, combos, offers, credit }

class _CardsView extends ConsumerStatefulWidget {
  const _CardsView({super.key});
  @override
  ConsumerState<_CardsView> createState() => _CardsViewState();
}

/// Cards opens on the wallet. Best combos and the credit picture are one tap
/// away on the switch under the total, not stacked below it.
class _CardsViewState extends ConsumerState<_CardsView> {
  _CardsPane _pane = _CardsPane.wallet;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final cards = ref.watch(myCardsProvider);
    final txs = ref.watch(transactionsProvider).value ?? const [];
    final catalog = ref.watch(catalogProvider);
    return AsyncView<List<CreditCard>>(
      value: cards,
      loading: const SkeletonList(rows: 3, height: 120),
      onRetry: () => ref.invalidate(myCardsProvider),
      builder: (list) {
        if (list.isEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EmptyState(
                icon: Icons.credit_card_outlined,
                title: 'No cards yet',
                message:
                    'Add the cards you carry. Pulse then tracks what each one '
                    'earns and which to use, all on this phone.',
                action: PrimaryButton(
                  label: 'Pick your cards',
                  expand: false,
                  onPressed: () => showQuickPickCards(context),
                ),
              ),
              const CardSuggestionsSection(),
              const CardCombosSection(),
              const SectionHeader('Welcome offers'),
              const WelcomeOffersSection(),
            ],
          );
        }
        final standings = cardStandings(
          list,
          txs,
          payday: ref.watch(payCycleProvider).value?.payday ?? 1,
        );
        // (the digit question sits above the totals, see below)
        final due = list.fold<double>(0, (a, k) => a + k.totalDue);
        final minDue = list.fold<double>(0, (a, k) => a + k.minDue);
        final limit = list.fold<double>(0, (a, k) => a + k.limit);
        final used = list.fold<double>(0, (a, k) => a + k.balance);
        final u = limit == 0 ? 0.0 : used / limit;
        final earned = standings.fold<double>(0, (a, s) => a + s.rewards);
        // Cards with no due day set have nothing to count down to.
        final dues = [
          for (final k in list)
            if (k.hasDueDate) dueInfo(k),
        ]..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
        final next = dues.isEmpty ? null : dues.first;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const DigitSuggestionBanner(),
            HeroNumber(
              label: 'Total due',
              value: due,
              caption: next == null
                  ? 'Add a due day to a card to see when to pay'
                  : 'Next: ${next.card.issuer} on ${DateFormat('d MMM').format(next.card.dueDate)}',
              captionColor: next != null && next.urgent ? c.warning : null,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.md,
                Space.gutter,
                Space.sm,
              ),
              child: Segmented<_CardsPane>(
                key: const Key('cards-pane'),
                segments: const {
                  _CardsPane.wallet: 'Wallet',
                  _CardsPane.combos: 'Combos',
                  _CardsPane.offers: 'Offers',
                  _CardsPane.credit: 'Credit',
                },
                value: _pane,
                onChanged: (v) => setState(() => _pane = v),
              ),
            ),
            if (_pane == _CardsPane.wallet) ...[
              SectionHeader(
                'Your cards',
                action: 'Ranked',
                onAction: () => context.pushOnce(Routes.cardsRanked),
              ),
              const SizedBox(height: Space.sm),
              WalletStack(
                count: list.length,
                faceBuilder: (_, i) => CaptureDotBadge(
                  cardId: list[i].id,
                  child: CreditCardVisual(card: list[i], elevated: true),
                ),
                heroTag: (i) => 'card-${list[i].id}',
                semanticLabel: (i) => cardName(list[i]),
                onTap: (i) {
                  ref
                      .read(analyticsProvider)
                      .track(AnalyticsEvent.cardRecommendationViewed('detail'));
                  openCardDetail(context, list, i);
                },
              ),
              if (dues.isNotEmpty) ...[
                const SectionHeader('Upcoming dues'),
                RowGroup(
                  indent: ListRow.leadingInset,
                  children: [
                    for (final d in dues)
                      DueRow(
                        d,
                        onTap: () =>
                            openCardDetail(context, list, list.indexOf(d.card)),
                      ),
                  ],
                ),
              ],
              const TabbyInstalmentsSection(),
              const FeeWatchStrip(),
            ],
            if (_pane == _CardsPane.combos) ...[
              const CardSuggestionsSection(),
              const CardCombosSection(limit: 3),
              AsyncView<List<CreditCard>>(
                value: catalog,
                loading: const SizedBox.shrink(),
                builder: (cat) => cat.isEmpty
                    ? const SizedBox.shrink()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SectionHeader('Discover'),
                          RowGroup(
                            indent: 56 + Space.md,
                            children: [for (final k in cat) _CatalogRow(k)],
                          ),
                        ],
                      ),
              ),
            ],
            if (_pane == _CardsPane.offers) ...const [
              CardPlannerSection(),
              WelcomeOffersSection(),
            ],
            if (_pane == _CardsPane.credit) ...[
              SummaryGrid(
                tiles: [
                  SummaryTile(
                    icon: Icons.payments_outlined,
                    label: 'Minimum',
                    value: Money.aed(minDue, decimals: false),
                    caption: 'due across cards',
                  ),
                  SummaryTile(
                    icon: Icons.speed_rounded,
                    label: 'Utilisation',
                    value: '${(u * 100).round()}%',
                    valueColor: u > 0.5
                        ? c.negative
                        : (u > 0.3 ? c.warning : null),
                    caption: u > 0.3 ? 'Aim for under 30%' : 'Healthy',
                  ),
                  SummaryTile(
                    icon: Icons.redeem_outlined,
                    label: 'Rewards this month',
                    value: Money.aed(earned, decimals: false),
                    valueColor: c.positive,
                    caption: 'earned so far',
                  ),
                ],
              ),
              const SectionHeader('Utilisation'),
              UtilisationChart(list),
              const CreditCapacitySection(),
            ],
          ],
        );
      },
    );
  }
}

class _AccountsView extends ConsumerWidget {
  const _AccountsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final accounts = ref.watch(bankAccountsProvider);
    final cf = ref.watch(cashflowProvider).value;
    return AsyncView<List<BankAccount>>(
      value: accounts,
      loading: const SkeletonList(rows: 3, height: 120),
      onRetry: () => ref.invalidate(bankAccountsProvider),
      builder: (list) {
        if (list.isEmpty) {
          return EmptyState(
            icon: Icons.account_balance_outlined,
            title: 'No accounts yet',
            message:
                'Add your bank accounts so balances and safe-to-spend are '
                'real. Alerts then keep them current.',
            action: PrimaryButton(
              label: 'Add an account',
              expand: false,
              onPressed: () => showPulseSheet<void>(
                context,
                builder: (_) => const AddAccountSheet(),
              ),
            ),
          );
        }
        final total = list.fold<double>(0, (a, k) => a + k.balance);
        final inflow = list.fold<double>(0, (a, k) => a + k.monthIn);
        final outflow = list.fold<double>(0, (a, k) => a + k.monthOut);
        final net = inflow - outflow;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HeroNumber(
              label: 'Total balance',
              value: total,
              caption:
                  'Across ${list.length} ${list.length == 1 ? 'account' : 'accounts'}',
            ),
            SummaryGrid(
              tiles: [
                SummaryTile(
                  icon: Icons.south_west_rounded,
                  label: 'In this month',
                  value: Money.aed(inflow, decimals: false),
                ),
                SummaryTile(
                  icon: Icons.north_east_rounded,
                  label: 'Out',
                  value: Money.aed(outflow, decimals: false),
                ),
                SummaryTile(
                  icon: Icons.swap_vert_rounded,
                  label: 'Net',
                  value:
                      '${net >= 0 ? '+' : '−'}${Money.aed(net.abs(), decimals: false)}',
                  valueColor: net >= 0 ? c.positive : c.negative,
                ),
              ],
            ),
            const SectionHeader('Your accounts'),
            const SizedBox(height: Space.sm),
            WalletStack(
              count: list.length,
              faceBuilder: (_, i) =>
                  AccountCardVisual(account: list[i], elevated: true),
              heroTag: (i) => 'account-${list[i].id}',
              semanticLabel: (i) => list[i].label,
              onTap: (i) => openAccountDetail(context, list, i),
            ),
            if (cf != null && cf.months.isNotEmpty) ...[
              const SectionHeader('Money in and out'),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  0,
                ),
                child: GroupedBarChart(
                  height: 120,
                  labels: [for (final m in cf.months) m.label],
                  title: (i) => i == cf.months.length - 1
                      ? '${cf.months[i].label} so far'
                      : cf.months[i].label,
                  series: [
                    ChartSeries('In', [
                      for (final m in cf.months) m.income,
                    ], c.textTertiary),
                    ChartSeries('Out', [
                      for (final m in cf.months) m.spend,
                    ], c.accent),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _CatalogRow extends ConsumerWidget {
  const _CatalogRow(this.card);
  final CreditCard card;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ListRow(
    leading: SizedBox(
      width: 56,
      child: CreditCardVisual(card: card, compact: true),
    ),
    title: '${card.issuer} ${card.name}',
    subtitle: [
      card.highlight,
      card.annualFee == 0
          ? 'No annual fee'
          : '${Money.aed(card.annualFee, decimals: false)} a year',
    ].where((s) => s.isNotEmpty).join(' · '),
    chevron: true,
    onTap: () {
      ref.read(analyticsProvider).track(AnalyticsEvent.cardAdded);
      ref.read(analyticsProvider).track(AnalyticsEvent.firstCardAdded);
      if (ref.read(repositoryProvider) is LocalPulseRepository) {
        showPulseSheet<void>(
          context,
          builder: (_) => AddCardSheet(initial: card),
          full: true,
        );
      }
    },
  );
}
