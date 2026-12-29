/// The Home "worth knowing" cards: what each says, where it opens, when it
/// applies, and the facts that decide that (#663).
///
/// Kept apart from `nudges.dart` (the controller and the card) so the
/// intro signals can read it without importing the scheduler back.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/cap_tracker.dart' show CapLevel;
import '../../core/router/router.dart';
import '../../core/utils/app_clock.dart';
import '../../data/cap_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/round_ups.dart' show roundUpPrefsProvider;
import '../../household/household_providers.dart' show jointDataProvider;
import 'intro/intro.dart';
import 'nudge_picker.dart';

export 'nudge_picker.dart';

bool _hasCards(NudgeSignals s) => s.hasCards;
bool _noStatements(NudgeSignals s) => !s.hasStatements;
bool _noGoals(NudgeSignals s) => !s.hasGoals;

/// In the order they are offered: what is useful right now (contextual,
/// they jump the queue), then what makes the numbers right, then the
/// features people tend not to find by themselves, then the occasional
/// "Did you know" spotlights. How often each may show is its intro's
/// (`intro/areas/home.dart`, same order, id `card_<id>`).
final nudges = <Nudge>[
  // Salary is a setup step (Home's "Finish setting up" card), and salary day
  // has its own Home card, so neither is a contextual nudge.
  Nudge(
    id: 'cap_near',
    icon: Icons.speed_rounded,
    title: 'Cashback cap nearly used',
    body: 'Which card should I use? names the next best card.',
    route: Routes.whichCard,
    trigger: (s) {
      final cap = s.capNear;
      if (cap == null) return null;
      // "SIB Cashback cap", not "SIB Cashback cashback cap".
      final what = cap.title.toLowerCase().contains('cashback')
          ? '${cap.title} cap'
          : '${cap.title} cashback cap';
      return NudgeMoment(
        '${cap.cardId}@${cap.cycle}',
        title: cap.hit ? 'Cashback cap used up' : 'Cashback cap nearly used',
        body: cap.hit
            ? 'Your $what is used up for this cycle. '
                  'Which card should I use? names the next best card.'
            : 'Your $what is nearly used. Which card '
                  'should I use? names the next best card.',
      );
    },
  ),
  Nudge(
    id: 'shared_cap',
    icon: Icons.people_outline_rounded,
    title: 'One cap for both of you',
    body:
        'Your household\'s spending on this card counts toward its one '
        'cashback cap.',
    route: Routes.household,
    trigger: (s) {
      final card = s.sharedCap;
      if (card == null || s.inHousehold != true) return null;
      return NudgeMoment(
        card.cardId,
        body:
            'You both pay with ${card.title}, so Pulse adds both of your '
            'spending into its one cashback cap. See it in Household.',
      );
    },
  ),
  Nudge(
    id: 'which_card',
    icon: Icons.bolt_rounded,
    title: 'Best card, before you pay',
    body:
        'Tap Which card should I use? on Home and Pulse names the card that '
        'earns most for what you are buying.',
    route: Routes.whichCard,
    // The Home row it points at is not there with one card.
    relevant: (s) => s.hasCards && s.severalCards,
  ),
  Nudge(
    id: 'statements',
    icon: Icons.fact_check_outlined,
    title: 'Check a statement',
    body: 'Add a card statement and Pulse flags anything missing or wrong.',
    route: Routes.statements,
    relevant: _noStatements,
  ),
  const Nudge(
    id: 'review',
    icon: Icons.inbox_outlined,
    title: 'Quick review',
    body: 'Swipe right if a transaction looks right, left to fix it.',
    route: Routes.review,
  ),
  Nudge(
    id: 'roundups',
    icon: Icons.savings_outlined,
    title: 'Round up to save',
    body:
        'Pulse tallies the change from each card payment toward a goal you '
        'pick. Turn it on in Goals.',
    // Its own view of Goals, so opening Goals is not finding round-ups.
    route: '${Routes.goals}?view=roundups',
    relevant: (s) => s.cardPayments30d >= 5 && s.roundUpsOn == false,
  ),
  Nudge(
    id: 'combos',
    icon: Icons.layers_outlined,
    title: 'Card combos',
    body: 'Some card pairs earn more together. See the best ones.',
    // The Combos pane of Cards (Compare cards ranks single cards).
    route: '${Routes.cards}?pane=combos',
    relevant: _hasCards,
  ),
  const Nudge(
    id: 'recurring',
    icon: Icons.event_repeat_rounded,
    title: 'Bills and subscriptions',
    body: 'Recurring finds the repeat payments so none surprise you.',
    route: Routes.recurring,
  ),
  Nudge(
    id: 'goals',
    icon: Icons.flag_outlined,
    title: 'Save toward something',
    body: 'Set a goal and watch how close you are.',
    route: Routes.goals,
    relevant: _noGoals,
  ),
  const Nudge(
    id: 'reports',
    icon: Icons.grid_view_rounded,
    title: 'Where the month went',
    body: 'Reports shows your spending at a glance.',
    route: Routes.reports,
  ),
  Nudge(
    id: 'household',
    icon: Icons.home_work_outlined,
    title: 'Share with a partner',
    body:
        'Sharing a card or budget with someone? Household adds up both of '
        'your spending, including one cashback cap on a card you both use.',
    route: Routes.household,
    relevant: (s) => s.inHousehold == false,
    // Splitting payments often: someone shares the spending.
    trigger: (s) => s.inHousehold == false && s.splitPayments60d >= 2
        ? const NudgeMoment('splits')
        : null,
  ),
  const Nudge(
    id: 'ask_pulse',
    icon: Icons.auto_awesome_rounded,
    title: 'Ask Pulse',
    body:
        'Tap Ask Pulse on Home, or the arrow on the button at the bottom '
        'right, and ask in your own words.',
    route: Routes.ai,
    needsPlus: true,
  ),
  const Nudge(
    id: 'backup',
    icon: Icons.cloud_upload_outlined,
    title: 'Back up your data',
    body: 'An encrypted copy lets you restore on a new phone.',
    route: Routes.backup,
  ),
  // "Did you know" spotlights: at most one every few days, once the queue
  // has nothing left.
  const Nudge(
    id: 'vault',
    icon: Icons.lock_outline_rounded,
    title: 'Family vault',
    body: 'Emergency access to your money details for the people you trust.',
    route: Routes.legacy,
  ),
  Nudge(
    id: 'salary_plan',
    icon: Icons.payments_outlined,
    title: 'Salary day plan',
    body:
        'On pay day, Pulse splits your salary into bills, card payments, '
        'goals and spending money.',
    route: Routes.salaryPlan,
    relevant: (s) => s.hasSalary,
  ),
  Nudge(
    id: 'benefits',
    icon: Icons.card_giftcard_rounded,
    title: 'Benefits wallet',
    body:
        'Lounge visits, spend-to-unlock perks and vouchers from every card '
        'you hold, in one place.',
    route: Routes.benefits,
    relevant: _hasCards,
  ),
  const Nudge(
    id: 'automations',
    icon: Icons.auto_mode_rounded,
    title: 'Auto-sort',
    body: 'Pulse sorts payments by shop name. Fix one and it remembers.',
    route: Routes.automations,
  ),
];

/// The facts the nudges are picked from, from providers Home already reads.
final nudgeSignalsProvider = Provider<NudgeSignals>((ref) {
  final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
  final txs = ref.watch(transactionsProvider).value ?? const <Transaction>[];
  final now = AppClock.now();
  final cardIds = {for (final c in cards) c.id};
  var cardPays = 0, splits = 0;
  var salaryLanded = false;
  for (final t in txs) {
    final age = now.difference(t.date);
    if (age.isNegative || age.inDays > 60) continue;
    if (t.othersShare > 0) splits++;
    if (t.isIncome &&
        !t.refund &&
        t.category.id == SpendCategory.salary.id &&
        age.inDays <= 45) {
      salaryLanded = true;
    }
    if (age.inDays <= 30 &&
        cardIds.contains(t.cardId) &&
        !t.isIncome &&
        t.inHome &&
        !t.excluded &&
        !t.isOwnTransfer) {
      cardPays++;
    }
  }
  final joint = ref.watch(jointDataProvider);
  final round = ref.watch(roundUpPrefsProvider);
  final watch = ref.watch(capWatchProvider).value;
  final near = watch == null || watch.isEmpty ? null : watch.first;
  final shared = ref
      .watch(capSnapshotProvider)
      .value
      ?.cards
      .where((c) => c.withPartner)
      .firstOrNull;
  return NudgeSignals(
    hasCards: cards.isNotEmpty,
    severalCards: cards.length > 1,
    hasStatements: (ref.watch(statementsProvider).value ?? const []).isNotEmpty,
    hasGoals: (ref.watch(goalsProvider).value ?? const []).isNotEmpty,
    hasSalary: salaryLanded || ref.watch(manualSalaryProvider).value != null,
    cardPayments30d: cardPays,
    splitPayments60d: splits,
    roundUpsOn: round.hasValue ? round.value!.enabled : null,
    inHousehold: joint.hasValue ? joint.value != null : null,
    capNear: near == null
        ? null
        : CapNearSignal(
            cardId: near.cardId,
            title: near.title,
            cycle: near.cycleStart.toIso(),
            hit: near.level == CapLevel.hit,
          ),
    sharedCap: shared == null
        ? null
        : SharedCapSignal(cardId: shared.cardId, title: shared.title),
  );
});

/// The intro id of the card [nudgeId] (`card_<id>`).
String nudgeIntroId(String nudgeId) => 'card_$nudgeId';

/// The card id of intro [introId], or null when it is not a Home card.
String? nudgeIdOfIntro(String introId) =>
    introId.startsWith('card_') ? introId.substring(5) : null;

/// The card with [id], or null.
Nudge? nudgeById(String id) {
  for (final n in nudges) {
    if (n.id == id) return n;
  }
  return null;
}

/// What the cards' own rules say now, for the scheduler: which cards apply
/// ([Nudge.relevant]) and which moments fire ([Nudge.trigger]), keyed by
/// intro id.
IntroSignals homeCardSignals(NudgeSignals s, [List<Nudge>? cards]) {
  final relevant = <String, bool>{};
  final moments = <String, IntroMoment>{};
  for (final n in cards ?? nudges) {
    final id = nudgeIntroId(n.id);
    if (n.relevant != null) relevant[id] = n.isRelevant(s);
    final m = n.trigger?.call(s);
    if (m != null)
      moments[id] = IntroMoment(m.key, title: m.title, body: m.body);
  }
  return IntroSignals(relevant: relevant, moments: moments);
}
