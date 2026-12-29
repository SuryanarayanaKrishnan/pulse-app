import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/tokens.dart';
import '../../core/router/app_shell.dart' show AppShellItems;
import '../../core/widgets/widgets.dart';
import '../../data/providers.dart';
import '../cards/card_widgets.dart';
import '../wallet/add_sheets.dart';
import 'dashboard/dashboard_controller.dart';
import 'dashboard/dashboard_editor.dart';
import 'dashboard/dashboard_layout.dart';
import 'dashboard/dashboard_tiles.dart';
import '../../core/utils/app_clock.dart';
import 'home_pocket.dart';
import 'home_extras.dart';
import '../onboarding/everything_found_screen.dart' show EverythingFoundLink;
import '../onboarding/setup_screen.dart' show SetupHomeCard, SetupHomePreview;
import '../onboarding/setup_steps.dart' show setupProgressProvider;
import '../coach/coach.dart';
import '../statements/found_card_prompt.dart';
import '../statements/locked_prompt.dart';
import '../goals/round_ups.dart' show RoundUpCard;
import '../reports/last_month_card.dart';
import '../salary/salary_sorter_screen.dart' show SalaryDayCard;

/// Home answers one question: how much can I safely spend today?
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final now = AppClock.now();
    // A brand-new on-device ledger has nothing to summarise yet.
    final accounts = ref.watch(bankAccountsProvider).value;
    final cards = ref.watch(myCardsProvider).value;
    final txs = ref.watch(transactionsProvider).value;
    // With one card there is nothing to choose: what is next moves up (#729).
    final oneCard = cards?.length == 1;
    final empty =
        accounts != null &&
        cards != null &&
        txs != null &&
        accounts.isEmpty &&
        cards.isEmpty &&
        txs.isEmpty;
    // Until the basics are done, Home leads with the setup card instead of
    // the generic "add an account" empty state.
    final setupLeft =
        !(ref.watch(setupProgressProvider).value?.complete ?? true);
    final dashState = ref.watch(dashboardProvider);
    final dash = ref.read(dashboardProvider.notifier);
    final editing = dashState.editing && !empty;
    final widgets = dashState.layout.active.widgets;
    final greeting = now.hour < 12
        ? 'Good morning'
        : (now.hour < 18 ? 'Good afternoon' : 'Good evening');
    // When the safe pace leads, Home is laid out around it: the number in
    // its green pocket, the quick chips, what is next, today's payments and
    // the goal. A person who put another widget first, or is editing, keeps
    // the plain list.
    final banded =
        !empty &&
        !editing &&
        widgets.isNotEmpty &&
        widgets.first.kind == DashKind.safeToSpend;
    final header = ScreenHeader(
      greeting,
      showSettings: !editing,
      subtitle: DateFormat('EEEE d MMMM').format(now),
      trailing: editing
          ? [
              TextAction(
                'Done',
                onTap: () {
                  Haptics.tap();
                  dash.setEditing(false);
                },
              ),
              const SizedBox(width: Space.md),
            ]
          : null,
    );
    return CoachHost(
      screen: CoachScreen.home,
      child: Scaffold(
        body: SafeArea(
          // Content scrolls under the status bar instead of being sliced off
          // at the safe-area line (it clipped the dashboard chips).
          top: false,
          bottom: false,
          child: RefreshIndicator(
            color: c.accent,
            backgroundColor: c.surface,
            onRefresh: () async {
              ref.invalidate(netWorthProvider);
              ref.invalidate(myCardsProvider);
              ref.invalidate(statementsProvider);
              ref.invalidate(splitGroupsProvider);
              invalidateLedger(ref);
            },
            child: ListView(
              padding: EdgeInsets.only(
                top: MediaQuery.paddingOf(context).top,
                bottom: AppShellItems.scrollClearance(context),
              ),
              children: [
                header,
                const CalmOfferHost(),

                // Statement prompts mount in every Home state: they ask by
                // themselves once (locked statement, unknown card), so an
                // empty ledger — exactly when Gmail/a statement just landed
                // during setup — must not drop them. They sit below the
                // lead/setup card, never above it.
                if (empty && !setupLeft) ...[
                  const _GetStarted(),
                  const LockedStatementPrompt(),
                  const FoundCardPrompt(),
                  const EverythingFoundLink(),
                ] else if (empty) ...[
                  const SetupHomeCard(),
                  const LockedStatementPrompt(),
                  const FoundCardPrompt(),
                  const EverythingFoundLink(),
                  const SetupHomePreview(),
                ] else ...[
                  if (editing)
                    const DashboardEditor()
                  else ...[
                    if (banded) ...[
                      DashTile(widgets[0], key: ValueKey(widgets[0].kind)),
                      // Prompts never bury the lead number, but they must
                      // mount near it: Home's ListView is lazy, so a prompt
                      // further down may never build (and never auto-ask)
                      // until the person scrolls.
                      const LockedStatementPrompt(),
                      const FoundCardPrompt(),
                      const EverythingFoundLink(),
                      // Review has its own row, with its count, right under
                      // the number, visible without scrolling.
                      if (!widgets.any((w) => w.kind == DashKind.review))
                        const ReviewTile(),
                      const HomeQuickChips(),
                      const LastMonthOffer(),
                      // Before-you-pay is the decision Home is opened for
                      // several times a day: its picks stay near the top.
                      if (!oneCard) const WhichCardRow(),
                      // Yesterday in one sentence and the one card worth a
                      // look.
                      TodaySlot(skip: {for (final w in widgets) w.kind}),
                      const NextUpCard(),
                      // Salary day: only once salary lands, until sorted.
                      const SalaryDayCard(),
                      // Today's payments take the place of the Recent
                      // widget; a person who removed it does not get it back.
                      if (widgets.any((w) => w.kind == DashKind.recentCaptures))
                        const TodayCard(),
                      if (!widgets.any((w) => w.kind == DashKind.goals))
                        const GoalStrip(),
                      // Only there once round-ups are turned on.
                      const RoundUpCard(),
                      for (final w in widgets.skip(1))
                        if (w.kind != DashKind.recentCaptures)
                          DashTile(w, key: ValueKey(w.kind)),
                    ] else
                      for (var i = 0; i < widgets.length; i++) ...[
                        DashTile(widgets[i], key: ValueKey(widgets[i].kind)),
                        // The calm part of Home: which card to use and the one
                        // insight worth knowing, right under the lead widget.
                        if (i == 0) ...[
                          // The daily habit group under the number: review,
                          // yesterday, the one insight, which card to reach for.
                          const SizedBox(height: Space.sm),
                          // Prompts never bury the lead number, but they must
                          // mount near it: Home's ListView is lazy, so a prompt
                          // below Review/Today/Which-card may never build (and
                          // never auto-ask) until the person scrolls.
                          const LockedStatementPrompt(),
                          const FoundCardPrompt(),
                          const EverythingFoundLink(),
                          // Review always has its own row on Home, with its
                          // count, right under the lead number.
                          if (!widgets.any((w) => w.kind == DashKind.review))
                            const ReviewTile(),
                          // Before-you-pay outranks the rotating insight: it is
                          // the decision Home is opened for, several times a day.
                          if (!oneCard) const WhichCardRow(),
                          const LastMonthOffer(),
                          TodaySlot(skip: {for (final w in widgets) w.kind}),
                          const SalaryDayCard(),
                        ],
                      ],
                    if (widgets.isEmpty) ...[
                      const SizedBox(height: Space.sm),
                      const LockedStatementPrompt(),
                      const FoundCardPrompt(),
                      const EverythingFoundLink(),
                      const ReviewTile(),
                      if (!oneCard) const WhichCardRow(),
                      const LastMonthOffer(),
                      const TodaySlot(),
                    ],
                    Padding(
                      padding: const EdgeInsets.only(top: Space.xl),
                      child: Center(
                        child: CoachTarget(
                          id: 'customise',
                          child: TextAction(
                            'Add to Home',
                            key: const Key('home-add-widget'),
                            onTap: () {
                              Haptics.tap();
                              dash.setEditing(true);
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// First run: the ledger is empty, so say what to do instead of showing zeros.
class _GetStarted extends StatelessWidget {
  const _GetStarted();
  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.waving_hand_outlined,
    title: 'Let us set up your money',
    message:
        'Add an account or a card. Pulse then reads your bank alerts on this '
        'phone and works out what is safe to spend. Nothing leaves the device.',
    action: PrimaryButton(
      label: 'Add an account or card',
      expand: false,
      onPressed: () => showAddMenu(context),
    ),
  );
}
