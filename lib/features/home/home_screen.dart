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
import 'home_extras.dart';
import '../onboarding/everything_found_screen.dart' show EverythingFoundLink;
import '../onboarding/setup_screen.dart' show SetupHomeCard, SetupHomePreview;
import '../onboarding/setup_steps.dart' show setupProgressProvider;
import '../coach/coach.dart';
import '../statements/found_card_prompt.dart';
import '../statements/locked_prompt.dart';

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
    // Home's own header is quieter than the other tabs': the date over a
    // short greeting, so the safe-to-spend figure is the one large thing on
    // the first screen. Editing keeps the plain title with its Done.
    final Widget header = editing
        ? ScreenHeader(
            greeting,
            subtitle: DateFormat('EEEE d MMMM').format(now),
            trailing: [
              TextAction(
                'Done',
                onTap: () {
                  Haptics.tap();
                  dash.setEditing(false);
                },
              ),
              const SizedBox(width: Space.md),
            ],
          )
        : HomeHeader(greeting: greeting, date: now);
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
                    for (var i = 0; i < widgets.length; i++) ...[
                      DashTile(widgets[i], key: ValueKey(widgets[i].kind)),
                      if (i == 0) ...[
                        // Prompts never bury the lead number, but they must
                        // mount near it: Home's ListView is lazy, so a prompt
                        // below the cards may never build (and never
                        // auto-ask) until the person scrolls.
                        const LockedStatementPrompt(),
                        const FoundCardPrompt(),
                        const EverythingFoundLink(),
                        // Two small tiles right under the number: Review
                        // (always on Home, with its count, so it never hides
                        // behind the floating buttons) and yesterday.
                        HomeTiles(
                          review: !widgets.any(
                            (w) => w.kind == DashKind.review,
                          ),
                        ),
                        // Before-you-pay outranks the rotating insight: it is
                        // the decision Home is opened for, several times a day.
                        const WhichCardRow(),
                        TodaySlot(skip: {for (final w in widgets) w.kind}),
                      ],
                    ],
                    if (widgets.isEmpty) ...[
                      const SizedBox(height: Space.sm),
                      const LockedStatementPrompt(),
                      const FoundCardPrompt(),
                      const EverythingFoundLink(),
                      const HomeTiles(),
                      const WhichCardRow(),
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
