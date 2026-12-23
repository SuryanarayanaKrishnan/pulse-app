import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/route_match.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/widgets/widgets.dart';
import '../../core/engine/cap_tracker.dart' show CapLevel;
import '../../data/cap_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/round_ups.dart' show roundUpPrefsProvider;
import '../../household/household_providers.dart' show jointDataProvider;
import '../auth/session.dart';
import 'nudge_picker.dart';
import 'tour_progress.dart';

export 'nudge_picker.dart';

bool _hasCards(NudgeSignals s) => s.hasCards;
bool _noStatements(NudgeSignals s) => !s.hasStatements;
bool _noGoals(NudgeSignals s) => !s.hasGoals;

/// In the order they are offered: what is useful right now (contextual,
/// they jump the queue), then what makes the numbers right, then the
/// features people tend not to find by themselves, then the occasional
/// "Did you know" spotlights.
final nudges = <Nudge>[
  // Salary is a setup step (Home's "Finish setting up" card), and salary day
  // has its own Home card, so neither is a contextual nudge.
  Nudge(
    id: 'cap_near',
    icon: Icons.speed_rounded,
    title: 'Cashback cap nearly used',
    body: 'Which card should I use? names the next best card.',
    route: Routes.whichCard,
    contextOnly: true,
    perMoment: true,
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
    contextOnly: true,
    maxShows: 1,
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
    relevant: _hasCards,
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
    spotlight: true,
  ),
  Nudge(
    id: 'salary_plan',
    icon: Icons.payments_outlined,
    title: 'Salary day plan',
    body:
        'On pay day, Pulse splits your salary into bills, card payments, '
        'goals and spending money.',
    route: Routes.salaryPlan,
    spotlight: true,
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
    spotlight: true,
    relevant: _hasCards,
  ),
  const Nudge(
    id: 'automations',
    icon: Icons.auto_mode_rounded,
    title: 'Auto-sort',
    body: 'Pulse sorts payments by shop name. Fix one and it remembers.',
    route: Routes.automations,
    spotlight: true,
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
        t.currency == 'AED' &&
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

@immutable
class NudgeStore {
  const NudgeStore({
    this.loaded = false,
    this.records = const {},
    this.opened = const {},
    this.lastMs,
    this.lastSpotlightMs,
  });
  final bool loaded;
  final Map<String, NudgeRecord> records;

  /// When each nudge's feature was last opened (ms), by any route.
  final Map<String, int> opened;
  final int? lastMs;
  final int? lastSpotlightMs;

  /// Nudges shown at least once.
  Set<String> get seen => {
    for (final e in records.entries)
      if (e.value.shows > 0 || e.value.tapped) e.key,
  };

  NudgeStore copyWith({
    Map<String, NudgeRecord>? records,
    Map<String, int>? opened,
    int? lastMs,
    int? lastSpotlightMs,
  }) => NudgeStore(
    loaded: true,
    records: records ?? this.records,
    opened: opened ?? this.opened,
    lastMs: lastMs ?? this.lastMs,
    lastSpotlightMs: lastSpotlightMs ?? this.lastSpotlightMs,
  );
}

/// Picks which nudge (if any) Home may show, with [pickNudge]'s rules, and
/// remembers what happened to each. Never while storage is unreadable, and
/// only after the intro tour.
class NudgeController extends Notifier<NudgeStore> {
  static const gap = nudgeGap;

  /// Older builds: one flag per nudge, set by either button. Still read so
  /// an upgrade keeps its state.
  static const seenPrefix = 'nudge.seen.';
  static const recPrefix = 'nudge.rec.';
  static const openedPrefix = 'nudge.opened.';
  static const lastKey = 'nudge.last';
  static const spotlightKey = 'nudge.spotlight';

  @override
  NudgeStore build() {
    _load();
    return const NudgeStore();
  }

  /// The nudge chosen for this app open. Stays put until the app restarts
  /// or it is answered.
  NudgePick? _chosen;

  Future<void> _load() async {
    try {
      final kv = ref.read(tourKvProvider);
      final recs = <String, NudgeRecord>{};
      final opened = <String, int>{};
      for (final n in nudges) {
        final rec = NudgeRecord.decode(await kv.read('$recPrefix${n.id}'));
        if (rec != null) {
          recs[n.id] = rec;
        } else if (await kv.read('$seenPrefix${n.id}') == '1') {
          recs[n.id] = NudgeRecord.fromOldSeen;
        }
        final o = int.tryParse(await kv.read('$openedPrefix${n.id}') ?? '');
        if (o != null) opened[n.id] = o;
      }
      final last = int.tryParse(await kv.read(lastKey) ?? '');
      final spot = int.tryParse(await kv.read(spotlightKey) ?? '');
      if (!ref.mounted) return;
      state = NudgeStore(
        loaded: true,
        records: recs,
        opened: opened,
        lastMs: last,
        lastSpotlightMs: spot,
      );
    } catch (_) {
      // No storage: stay quiet.
    }
  }

  /// What [current] would return, without choosing it. Home's Today slot
  /// uses it to let a contextual nudge take the place of the cap card.
  NudgePick? peek() {
    if (!state.loaded) return null;
    if (!ref.read(tourProgressProvider).tourSeen) return null;
    // Not on sample money (back in the demo from sign-in, #660).
    if (ref.read(sessionProvider).demo) return null;
    if (_chosen != null) return _chosen;
    return pickNudge(
      all: nudges,
      signals: ref.read(nudgeSignalsProvider),
      records: state.records,
      opened: state.opened,
      lastMs: state.lastMs,
      lastSpotlightMs: state.lastSpotlightMs,
      now: AppClock.now().millisecondsSinceEpoch,
    );
  }

  /// The nudge to show now, or null. Choosing it counts as a showing.
  NudgePick? current() {
    final p = peek();
    if (p == null || _chosen != null) return p;
    _chosen = p;
    final now = AppClock.now().millisecondsSinceEpoch;
    // Recorded after this frame: state must not change while building.
    Future.microtask(() {
      if (ref.mounted) _stamp(p, now);
    });
    return p;
  }

  Future<void> _stamp(NudgePick p, int now) async {
    final rec = (state.records[p.id] ?? const NudgeRecord()).shown(
      now,
      moment: p.nudge.perMoment ? p.moment?.key : null,
    );
    final spot = p.kind == NudgeKind.spotlight;
    state = state.copyWith(
      records: {...state.records, p.id: rec},
      lastMs: now,
      lastSpotlightMs: spot ? now : null,
    );
    try {
      final kv = ref.read(tourKvProvider);
      await kv.write('$recPrefix${p.id}', rec.encode());
      await kv.write(lastKey, '$now');
      if (spot) await kv.write(spotlightKey, '$now');
    } catch (_) {}
  }

  Future<void> _save(String id, NudgeRecord rec, {int? openedAt}) async {
    _chosen = null;
    state = state.copyWith(
      records: {...state.records, id: rec},
      opened: openedAt == null ? null : {...state.opened, id: openedAt},
    );
    try {
      final kv = ref.read(tourKvProvider);
      await kv.write('$recPrefix$id', rec.encode());
      if (openedAt != null) await kv.write('$openedPrefix$id', '$openedAt');
    } catch (_) {}
  }

  /// The card was tapped: it never comes back.
  Future<void> tapped(String id) {
    final now = AppClock.now().millisecondsSinceEpoch;
    return _save(
      id,
      (state.records[id] ?? const NudgeRecord()).tap(),
      openedAt: now,
    );
  }

  /// The card was closed with its X: it may return once, much later.
  Future<void> dismissed(String id) => _save(
    id,
    (state.records[id] ?? const NudgeRecord()).dismiss(
      AppClock.now().millisecondsSinceEpoch,
    ),
  );

  /// A screen opened ([location]: its path and query): when it is a
  /// nudge's feature, that nudge does not come back to introduce what the
  /// person already found. A view (`?view=`, `?pane=`) only counts for the
  /// nudge that names it ([routeOpens]).
  Future<void> noteOpened(String location) async {
    final ids = [
      for (final n in nudges)
        if (routeOpens(n.route, location)) n.id,
    ];
    if (ids.isEmpty || !state.loaded) return;
    final now = AppClock.now().millisecondsSinceEpoch;
    state = state.copyWith(
      opened: {...state.opened, for (final id in ids) id: now},
    );
    try {
      final kv = ref.read(tourKvProvider);
      for (final id in ids) {
        await kv.write('$openedPrefix$id', '$now');
      }
    } catch (_) {}
  }

  Future<void> resetAll() async {
    state = const NudgeStore(loaded: true);
    _chosen = null;
    try {
      final kv = ref.read(tourKvProvider);
      for (final n in nudges) {
        await kv.remove('$seenPrefix${n.id}');
        await kv.remove('$recPrefix${n.id}');
        await kv.remove('$openedPrefix${n.id}');
      }
      await kv.remove(lastKey);
      await kv.remove(spotlightKey);
    } catch (_) {}
  }
}

final nudgeProvider = NotifierProvider<NudgeController, NudgeStore>(
  NudgeController.new,
);

/// The one quiet "worth knowing" card on Home. The whole card opens the
/// feature; the X puts it away. Nothing when no nudge is due.
class NudgeCard extends ConsumerStatefulWidget {
  const NudgeCard({super.key});
  @override
  ConsumerState<NudgeCard> createState() => _NudgeCardState();
}

class _NudgeCardState extends ConsumerState<NudgeCard> {
  bool _hidden = false;

  @override
  Widget build(BuildContext context) {
    ref.watch(nudgeProvider);
    ref.watch(tourProgressProvider);
    ref.watch(nudgeSignalsProvider);
    if (_hidden) return const SizedBox.shrink();
    final n = ref.read(nudgeProvider.notifier).current();
    if (n == null) return const SizedBox.shrink();
    final c = context.pc;
    final label = switch (n.kind) {
      NudgeKind.spotlight => 'Did you know',
      NudgeKind.contextual => 'Right now',
      NudgeKind.queue => null,
    };
    void open() {
      ref.read(nudgeProvider.notifier).tapped(n.id);
      setState(() => _hidden = true);
      context.push(n.nudge.route);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.md,
        Space.gutter,
        0,
      ),
      child: Semantics(
        container: true,
        child: SurfaceCard(
          key: const Key('nudge_card'),
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.md + 2,
            Space.xs,
            Space.md + 2,
          ),
          onTap: open,
          child: Row(
            key: Key('nudge_${n.id}'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconWell(n.nudge.icon, color: c.accent),
              const SizedBox(width: Space.md),
              Expanded(
                child: Semantics(
                  button: true,
                  key: const Key('nudge_open'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (label != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            label,
                            key: const Key('nudge_label'),
                            style: context.tt.labelSmall!.copyWith(
                              color: c.accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      Text(n.title, style: context.tt.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        n.body,
                        style: context.tt.bodySmall!.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Dismiss',
                excludeSemantics: true,
                child: GestureDetector(
                  key: const Key('nudge_dismiss'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    ref.read(nudgeProvider.notifier).dismissed(n.id);
                    setState(() => _hidden = true);
                  },
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: c.textTertiary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
