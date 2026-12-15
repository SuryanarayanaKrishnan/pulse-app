import '../onboarding/setup_screen.dart' show SetupHomeCard;
import '../onboarding/setup_steps.dart' show setupProgressProvider;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../capture/auto_capture_state.dart';
import '../../core/engine/dates.dart' show toDubaiDate;
import '../../core/engine/review.dart';
import '../../core/utils/app_clock.dart';
import '../../core/router/router.dart';
import '../../core/utils/money.dart';
import '../../core/utils/text_scale.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/card_util.dart';
import '../../data/daily_recap.dart';
import '../../data/cap_providers.dart';
import '../../data/overrun_providers.dart';
import '../../data/providers.dart';
import '../budgets/overrun_section.dart';
import '../capture/auto_capture_card.dart';
import '../cards/cap_watch_card.dart';
import '../cards/card_widgets.dart';
import '../review/review_state.dart';
import '../tour/nudges.dart';
import 'dashboard/dashboard_controller.dart';
import 'dashboard/dashboard_layout.dart';
import 'health_sheet.dart';

/// "N to review": one tap to the review list. Always on Home, under Today,
/// so a person always knows where to check payments; it says "Nothing to
/// review" when the list is empty.
class ReviewTile extends ConsumerWidget {
  const ReviewTile({super.key, this.asTile = false});

  /// Drawn as one of Home's two small tiles under the lead number.
  final bool asTile;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final n = ref.watch(reviewCountProvider).value;
    if (n == null) return const SizedBox.shrink();
    final streak = streakLabel(ref.watch(reviewStreakProvider));
    if (asTile) {
      return HomeFactTile(
        key: const ValueKey('review-card-home'),
        label: 'Review',
        value: n > 0 ? '$n to review' : 'Nothing to review',
        sub: n > 0 ? 'Check them in one list' : (streak ?? 'All caught up'),
        dot: n > 0 ? c.accent : null,
        onTap: () => context.push(Routes.review),
      );
    }
    // Caught up is the daily-habit reward, not another card competing with
    // the hero: one quiet line. A queue that needs action keeps its card.
    if (n == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.gutter,
          Space.xs,
          Space.gutter,
          0,
        ),
        child: Pressable(
          onTap: () => context.push(Routes.review),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              key: const ValueKey('review-card-home'),
              children: [
                Icon(
                  Icons.check_circle_outline_rounded,
                  color: c.positive,
                  size: 20,
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  // Two texts, one line: the state reads first and exactly,
                  // the streak is the quiet reward after it. The streak
                  // truncates first at large text, never the state.
                  child: Row(
                    children: [
                      Text(
                        'Nothing to review',
                        style: context.tt.bodyMedium?.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                      Flexible(
                        child: Text(
                          ' · ${streak ?? 'All caught up'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.tt.bodyMedium?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: c.textTertiary,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.md,
        Space.gutter,
        0,
      ),
      child: SurfaceCard(
        key: const ValueKey('review-card-home'),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.md + 2,
        ),
        onTap: () => context.push(Routes.review),
        child: Row(
          children: [
            IconWell(
              n > 0 ? Icons.layers_outlined : Icons.check_rounded,
              color: c.textSecondary,
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    n > 0 ? '$n to review' : 'Nothing to review',
                    style: context.tt.titleSmall,
                  ),
                  Text(
                    n > 0
                        ? 'Check them in one list'
                        : (streak ?? 'All caught up'),
                    style: context.tt.bodySmall,
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.textTertiary, size: 20),
          ],
        ),
      ),
    );
  }
}

class HealthTile extends ConsumerWidget {
  const HealthTile({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final h = ref.watch(healthScoreProvider).value;
    if (h == null || h.insufficient) return const SizedBox.shrink();
    final tone = h.score >= 60
        ? c.calm
        : h.score >= 40
        ? c.warning
        : c.negative;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Today'),
        RowGroup(
          children: [
            ListRow(
              leading: ProgressRing(
                progress: h.score / 100,
                size: 32,
                stroke: 3,
                color: tone,
              ),
              title: 'Financial health ${h.score} · ${h.band}',
              subtitle: h.readiness,
              chevron: true,
              onTap: () =>
                  showPulseSheet<void>(context, builder: (_) => HealthSheet(h)),
            ),
          ],
        ),
      ],
    );
  }
}

/// Family shortcut, one row.
class FamilyTile extends StatelessWidget {
  const FamilyTile({super.key});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RowGroup(
        children: [
          ListRow(
            title: 'Household',
            subtitle: 'Budgets and goals you share, with privacy per person',
            chevron: true,
            onTap: () => context.push(Routes.household),
          ),
        ],
      ),
    ],
  );
}

/// Monthly close shortcut, one row.
class CloseTile extends ConsumerWidget {
  const CloseTile({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final statements = ref.watch(statementsProvider).value;
    if (statements == null) return const SizedBox.shrink();
    final attention = statements.where((s) => s.needsAttention).length;
    return RowGroup(
      children: [
        ListRow(
          title: 'Check my statements',
          subtitle: attention == 0
              ? 'Every statement matches'
              : '$attention ${attention == 1 ? 'statement needs' : 'statements need'} you',
          subtitleColor: attention == 0 ? null : c.warning,
          chevron: true,
          onTap: () => context.push(Routes.statements),
        ),
      ],
    );
  }
}

/// The card payment most worth acting on: overdue or due within five days.
/// Pure, so the ranking is tested without a widget.
DueInfo? urgentBill(Iterable<CreditCard> cards, {DateTime? today}) {
  final dues =
      [
          for (final k in cards)
            if (k.totalDue > 0 && k.hasDueDate) dueInfo(k, today: today),
        ].where((d) => d.urgent).toList()
        ..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
  return dues.isEmpty ? null : dues.first;
}

/// One line for a bill that is due soon. Neutral icon, warning or negative
/// colour only on the date.
class BillDueLine extends StatelessWidget {
  const BillDueLine(this.info, {super.key});
  final DueInfo info;
  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tone = info.overdue ? c.negative : c.warning;
    final when = info.overdue
        ? 'overdue'
        : (info.daysLeft == 0
              ? 'due today'
              : 'due in ${info.daysLeft} ${info.daysLeft == 1 ? 'day' : 'days'}');
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.md,
        Space.gutter,
        0,
      ),
      child: SurfaceCard(
        key: const ValueKey('bill-due-home'),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.md + 2,
        ),
        onTap: () => context.go(Routes.cards),
        child: Row(
          children: [
            IconWell(Icons.event_outlined, color: c.textSecondary),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${cardName(info.card)} $when',
                    style: context.tt.titleSmall,
                  ),
                  Text(
                    'Full ${Money.aed(info.totalDue, decimals: false)}',
                    style: context.tt.bodySmall?.copyWith(color: tone),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.textTertiary, size: 20),
          ],
        ),
      ),
    );
  }
}

/// The one thing worth knowing right now, in this order: a bill due within
/// five days, a budget overrun, then a reward cap. Items to review are not
/// here: they have their own fixed row on Home ([ReviewTile]), because a
/// rotating slot hid them behind capture setup and bills. Each of
/// these is also a Home widget a person can add, and then it is not repeated
/// here. Null when there is nothing.
Widget? topInsightFor(WidgetRef ref, {Set<DashKind> skip = const {}}) {
  final cards = ref.watch(myCardsProvider).value;
  final bill = cards == null || skip.contains(DashKind.upcoming)
      ? null
      : urgentBill(cards);
  if (bill != null) return BillDueLine(bill);
  final overrun = skip.contains(DashKind.overrun)
      ? null
      : ref.watch(overrunReportProvider).value;
  if (overrun != null && overrun.items.isNotEmpty) {
    return const OverrunHomeLine();
  }
  final caps = skip.contains(DashKind.capWatch)
      ? null
      : ref.watch(capWatchProvider).value;
  if (caps != null && caps.isNotEmpty) return const CapWatchCard();
  return null;
}

class TopInsight extends ConsumerWidget {
  const TopInsight({super.key, this.skip = const {}});

  /// Kinds already on this dashboard.
  final Set<DashKind> skip;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      topInsightFor(ref, skip: skip) ?? const SizedBox.shrink();
}

/// Home's "Today" block: at most one card (yesterday's sentence is the
/// Yesterday tile under the lead number now).
/// Before this, up to five cards (capture setup, a tip, a bill, an overrun,
/// items to review) could stack up on Home at once. Now they queue: a bill
/// due soon first, then automatic capture (Pulse is only as good as what it
/// sees), then the other insights, then a tip. Until setup is finished,
/// "Finish setting up" takes the slot after a due bill.
class TodaySlot extends ConsumerWidget {
  const TodaySlot({super.key, this.skip = const {}});
  final Set<DashKind> skip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref.watch(myCardsProvider).value;
    // The "Upcoming bills and dues" widget already lists it.
    final bill = cards == null || skip.contains(DashKind.upcoming)
        ? null
        : urgentBill(cards);
    final capture = ref.watch(autoCaptureCardProvider).value;
    final hasCapture =
        capture != null && capture.kind != AutoCaptureCardKind.none;
    // Until the basics are done, setup is the one card (it includes capture).
    final setup = ref.watch(setupProgressProvider).value;
    final setupLeft = setup != null && !setup.complete;
    final Widget card = bill != null
        ? BillDueLine(bill)
        : setupLeft
        ? const SetupHomeCard()
        : hasCapture
        ? const AutoCaptureCard()
        : topInsightFor(ref, skip: skip) ?? const NudgeCard();
    return Column(
      key: const Key('today_slot'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [card],
    );
  }
}

/// Shows the one-time "Try the calm Home" offer to people who had set Home up
/// before the calm default. Yes is the main button; closing the sheet keeps
/// their Home as it is. It never comes back.
class CalmOfferHost extends ConsumerStatefulWidget {
  const CalmOfferHost({super.key});
  @override
  ConsumerState<CalmOfferHost> createState() => _CalmOfferHostState();
}

class _CalmOfferHostState extends ConsumerState<CalmOfferHost> {
  var _shown = false;

  Future<void> _show() async {
    _shown = true;
    final ctl = ref.read(dashboardProvider.notifier);
    await showPulseSheet<void>(
      context,
      builder: (sheet) => SheetScaffold(
        title: 'Try the calmer Home?',
        subtitle:
            'Home shows safe to spend, the card to use and one thing worth '
            'knowing. Everything else is one tap away under Add to Home.',
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PrimaryButton(
              key: const Key('calm-offer-yes'),
              label: 'Try calm Home',
              onPressed: () {
                ctl.answerCalmOffer(calm: true);
                Navigator.of(sheet).pop();
              },
            ),
            const SizedBox(height: Space.sm),
            TextAction(
              'Keep my Home',
              key: const Key('calm-offer-no'),
              onTap: () {
                ctl.answerCalmOffer(calm: false);
                Navigator.of(sheet).pop();
              },
            ),
          ],
        ),
        child: const SizedBox.shrink(),
      ),
    );
    // Closed without choosing: keep their Home, and do not ask again.
    if (mounted && ref.read(dashboardProvider).offerCalm) {
      await ctl.answerCalmOffer(calm: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final offer = ref.watch(dashboardProvider.select((d) => d.offerCalm));
    if (offer && !_shown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_shown) _show();
      });
    }
    return const SizedBox.shrink();
  }
}

/// Home's two small tiles under the lead number: what waits for a look, and
/// yesterday in one figure. Side by side; stacked at large text.
class HomeTiles extends StatelessWidget {
  const HomeTiles({super.key, this.review = true});

  /// False when Review is a Home widget of its own, so it is not drawn twice.
  final bool review;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      if (review) const ReviewTile(asTile: true),
      const YesterdayTile(),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.xl,
        Space.gutter,
        0,
      ),
      child: context.largeText || tiles.length == 1
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) const SizedBox(height: Space.md),
                  tiles[i],
                ],
              ],
            )
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[0]),
                  const SizedBox(width: Space.md),
                  Expanded(child: tiles[1]),
                ],
              ),
            ),
    );
  }
}

/// Yesterday in one figure: what was spent, on how many payments and where
/// most of it went. Worked out on this phone by the Budget's spend rule.
class YesterdayTile extends ConsumerWidget {
  const YesterdayTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final txs = ref.watch(transactionsProvider).value;
    if (txs == null) return const SizedBox.shrink();
    final r = dailyRecap(txs, today: toDubaiDate(AppClock.now()));
    final none = r.count == 0 || r.spent <= 0;
    final sub = none
        ? null
        : [
            '${r.count} ${r.count == 1 ? 'payment' : 'payments'}',
            if (r.topMerchant != null) 'most at ${r.topMerchant}',
          ].join(' · ');
    return Semantics(
      label: r.line,
      excludeSemantics: true,
      child: HomeFactTile(
        key: const Key('daily_recap'),
        label: 'Yesterday',
        value: none ? 'Nothing spent' : Money.aed(r.spent, decimals: false),
        sub: sub,
        onTap: () => context.go(Routes.activity),
      ),
    );
  }
}

/// A small fact on a soft tile: a 13 label over a 17 semibold value, and an
/// optional quiet line under it.
class HomeFactTile extends StatelessWidget {
  const HomeFactTile({
    super.key,
    required this.label,
    required this.value,
    this.sub,
    this.dot,
    this.onTap,
  });
  final String label;
  final String value;
  final String? sub;

  /// A small accent dot beside the label for something waiting.
  final Color? dot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return SoftTile(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.labelMedium?.copyWith(
                      color: c.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (dot != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: Space.xs),
            Text(
              value,
              maxLines: context.largeText ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: context.tt.titleMedium?.copyWith(
                color: c.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (sub != null) ...[
              const SizedBox(height: 2),
              Text(
                sub!,
                maxLines: context.largeText ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.bodySmall?.copyWith(
                  color: c.textSecondary,
                  fontSize: 13,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
