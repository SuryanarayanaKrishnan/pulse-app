import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/capture_health_providers.dart' show CaptureDotBadge;

import 'package:intl/intl.dart';

import '../../core/analytics/analytics.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/money.dart';
import '../../data/widget_snapshot.dart' show nextCardBill;
import '../../core/widgets/widgets.dart';
import '../../data/best_moves.dart';
import '../../data/card_ranking.dart';
import '../../data/cap_providers.dart' show capSnapshotProvider;
import '../../core/engine/benefits_wallet.dart' show benefitsWallet;
import '../../data/benefits_providers.dart' show benefitsItemsProvider;
import 'benefits_wallet_screen.dart' show BenefitsWalletTile;
import '../../data/card_face_summary.dart';
import '../../data/card_glance.dart';
import 'card_face_strip.dart';
import '../../data/card_util.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/local/local_repository.dart';
import '../../data/why_number.dart' show whyCardDues;
import '../why/why_sheet.dart' show showWhyTreeSheet;
import '../wallet/accounts_view.dart';
import '../wallet/add_sheets.dart';
import '../wallet/wallet_sections.dart';
import '../wallet/wallet_stack.dart';
import '../wallet/spotted_accounts.dart';
import 'card_value_widgets.dart' show FeeWatchStrip;
import 'card_glance_section.dart';
import 'card_widgets.dart';
import 'combo_widgets.dart';
import 'credit_capacity.dart';
import 'digit_widgets.dart';
import 'quick_pick_sheet.dart';
import 'tabby_instalments_section.dart';
import 'suggestion_widgets.dart';
import 'card_news_section.dart';
import 'card_planner_section.dart';
import 'welcome_offers_section.dart';
import 'benefits_wallet_section.dart';
import '../tour/tab_tip.dart';
import '../tour/tour_progress.dart';
import '../coach/coach.dart';
import '../tour/intro/intro_marks.dart';

/// Cards as a wallet: what is due first, then the stack. Tap a card to open
/// it; swipe between cards inside. One menu only (Wallet, Combos, Offers,
/// Credit). Bank accounts sit under your cards on Wallet; Wealth's "Bank and
/// cash" tile opens the same list.
class CardsScreen extends ConsumerWidget {
  const CardsScreen({super.key, this.pane});

  /// `?pane=` from the route: `combos`, `offers` or `credit` opens on that
  /// switch position (Search's "Credit", "Welcome offers"). Null keeps the
  /// one the person is on.
  final String? pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                _CardsView(pane: pane),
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
  const _CardsView({this.pane});
  final String? pane;
  @override
  ConsumerState<_CardsView> createState() => _CardsViewState();
}

/// Cards opens on the wallet. Best combos and the credit picture are one tap
/// away on the switch under the total, not stacked below it.
class _CardsViewState extends ConsumerState<_CardsView> {
  late _CardsPane _pane = _paneNamed(widget.pane) ?? _CardsPane.wallet;

  /// Opening a pane tells the intros its feature was seen (#662).
  static const _paneFacts = {
    _CardsPane.combos: IntroFact.openedCombos,
    _CardsPane.offers: IntroFact.openedOffers,
    _CardsPane.credit: IntroFact.openedCredit,
  };

  static _CardsPane? _paneNamed(String? name) =>
      _CardsPane.values.where((p) => p.name == name).firstOrNull;

  /// After the frame: a link opens a pane while the tree builds, and
  /// providers must not change then.
  void _noteSeen(_CardsPane p) {
    final fact = _paneFacts[p];
    if (fact == null) return;
    Future.microtask(() {
      if (mounted) unawaited(ref.read(introMarksProvider.notifier).mark(fact));
    });
  }

  @override
  void initState() {
    super.initState();
    _noteSeen(_pane);
  }

  @override
  void didUpdateWidget(_CardsView old) {
    super.didUpdateWidget(old);
    // The tab stays alive: a link to a pane while Cards is open switches it.
    final asked = _paneNamed(widget.pane);
    if (widget.pane != old.pane && asked != null) {
      _pane = asked;
      _noteSeen(asked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final cards = ref.watch(myCardsProvider);
    final txs = ref.watch(transactionsProvider).value ?? const [];
    final catalog = ref.watch(catalogProvider);
    final fresh = ref.watch(newHighValueCombosProvider);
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
              // Debit-only people still see their balances here.
              const AccountsView(compact: true),
              const SpottedAccountsSection(),
              const CardSuggestionsSection(),
              const CardCombosSection(),
              const CardNewsSection(),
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
        // A card with no bill in yet has no known minimum either.
        final owing = [
          for (final k in list)
            if (k.billState != BillState.paid) k,
        ];
        final notIn = owing.where((k) => !k.billKnown).length;
        final minKnown = owing
            .where((k) => k.billKnown && (k.minDue > 0 || k.minCovered))
            .length;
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
        final bill = nextCardBill(list, today: AppClock.now());
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const DigitSuggestionBanner(),
            // Total due sits in the forest card, the same family as Home's
            // number; its colours come from the card.
            ForestCard(
              key: const Key('cards_hero'),
              padding: const EdgeInsets.fromLTRB(0, Space.sm + 2, 0, 0),
              child: Builder(
                builder: (context) => HeroNumber(
                  label: cardDuesLabel(list),
                  value: due,
                  onTap: () => showWhyTreeSheet(
                    context,
                    (ref) =>
                        whyCardDues(ref.watch(myCardsProvider).value ?? list),
                  ),
                  caption: next == null
                      ? 'Add a due day to a card to see when to pay'
                      : next.overdue
                      ? 'Overdue: ${next.card.issuer} ${next.card.name}, '
                            'due ${DateFormat('d MMM').format(next.card.dueDate)}'
                      : (bill == null
                            ? notIn > 0
                                  ? '$notIn ${notIn == 1 ? 'bill' : 'bills'} not in yet'
                                  : 'Nothing owed on your cards'
                            : 'Next: $bill'),
                  captionColor: next != null && next.urgent
                      ? context.pc.warning
                      : null,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.xs,
                Space.gutter,
                Space.sm,
              ),
              child: CoachTarget(
                id: 'pane',
                child: Segmented<_CardsPane>(
                  key: const Key('cards-pane'),
                  segments: const {
                    _CardsPane.wallet: 'Wallet',
                    _CardsPane.combos: 'Combos',
                    _CardsPane.offers: 'Offers',
                    _CardsPane.credit: 'Credit',
                  },
                  value: _pane,
                  badges: {
                    if (fresh.isNotEmpty) _CardsPane.combos,
                    // A benefit dying this week is visible from Wallet,
                    // not only after opening Offers.
                    if (benefitsWallet(
                      ref.watch(benefitsItemsProvider).value ?? const [],
                      now: AppClock.now(),
                    ).expiringSoon.any(
                      (b) => (b.daysLeft(AppClock.now()) ?? 99) <= 7,
                    ))
                      _CardsPane.offers,
                  },
                  onChanged: (v) {
                    setState(() => _pane = v);
                    _noteSeen(v);
                    // Opening Combos counts as seeing what is new there.
                    if (v == _CardsPane.combos && fresh.isNotEmpty) {
                      ref.read(seenCombosProvider.notifier).markSeen(fresh);
                    }
                  },
                ),
              ),
            ),
            if (_pane == _CardsPane.wallet) ...[
              const CoachTarget(
                id: 'which',
                child: TabTip(tab: TipTab.cards, child: WhichCardRow()),
              ),
              SectionHeader(
                'Your cards',
                action: 'Compare cards',
                onAction: () => context.pushOnce(Routes.cardsRanked),
              ),
              const SizedBox(height: Space.sm),
              Builder(
                builder: (context) {
                  // Stack faces carry the money: due pill, minimum and the
                  // cashback cap ring on each card's visible top edge, from
                  // the same glance data as the list below.
                  final glances = {
                    for (final g in cardGlances(
                      cards: list,
                      caps:
                          ref.watch(capSnapshotProvider).value?.cards ??
                          const [],
                      best: ref.watch(bestByCategoryProvider).value ?? const [],
                    ))
                      g.card.id: g,
                  };
                  final readyKeys = benefitReadyCardKeys(
                    ref.watch(benefitsItemsProvider).value ?? const [],
                    DateTime.now(),
                  );
                  CardFaceSummary summaryFor(int i) => cardFaceSummary(
                    glances[list[i].id] ??
                        CardGlance(card: list[i], earnedAed: 0),
                    benefitReady:
                        readyKeys.contains(list[i].id) ||
                        readyKeys.contains(list[i].catalogId),
                    cardLabel: cardName(list[i]),
                  );
                  return WalletStack(
                    // Peek fits identity row + due pill with no overlap.
                    peek: 86,
                    count: list.length,
                    faceBuilder: (_, i) => CaptureDotBadge(
                      cardId: list[i].id,
                      child: Stack(
                        children: [
                          CreditCardVisual(
                            card: list[i],
                            elevated: true,
                            stackedHeader: true,
                            // Due + best-use pills own the chip's band.
                            hideChip: true,
                          ),
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: CardFaceStrip(
                              summary: summaryFor(i),
                              issuer: list[i].issuer,
                              product: list[i].name,
                              expanded: i == list.length - 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                    heroTag: (i) => 'card-${list[i].id}',
                    semanticLabel: (i) => summaryFor(i).semantics,
                    onTap: (i) {
                      ref
                          .read(analyticsProvider)
                          .track(
                            AnalyticsEvent.cardRecommendationViewed('detail'),
                          );
                      openCardDetail(context, list, i);
                    },
                  );
                },
              ),
              CardGlanceSection(
                cards: list,
                onOpen: (k) => openCardDetail(context, list, list.indexOf(k)),
              ),
              const BenefitsWalletTile(),
              const AccountsView(compact: true),
              const SpottedAccountsSection(),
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
            // The planner (and its one action) leads; news and welcome
            // offers are one summary row each, open in one tap (#399).
            if (_pane == _CardsPane.offers) ...const [
              BenefitsWalletSection(),
              CardPlannerSection(),
              CardNewsSection(disclosure: true),
              WelcomeOffersSection(disclosure: true),
            ],
            if (_pane == _CardsPane.credit) ...[
              SummaryGrid(
                tiles: [
                  SummaryTile(
                    icon: Icons.payments_outlined,
                    label: 'Minimum',
                    value: owing.isNotEmpty && minKnown == 0
                        ? 'Not known'
                        : Money.aed(minDue, decimals: false),
                    caption: owing.isNotEmpty && minKnown == 0
                        ? 'shows from your statements'
                        : minKnown < owing.length
                        ? 'on $minKnown of ${owing.length} cards so far'
                        : 'due across cards',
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
