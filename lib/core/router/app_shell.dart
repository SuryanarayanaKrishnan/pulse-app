import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/best_moves.dart';
import '../../data/providers.dart';
import '../../features/rewards/reward_moment.dart';
import '../../features/assistant/assistant_sheet.dart'
    show assistantButtonClearance;
import '../../features/tour/tab_tip.dart';
import '../../features/tour/tour_progress.dart';
import '../analytics/analytics.dart';

import '../theme/tokens.dart';
import '../widgets/haptics.dart';

/// Bottom-nav shell: Home, Budget, Cards, Splits, Wealth.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const _names = ['/home', '/budget', '/cards', '/splits', '/wealth'];

  @override
  void initState() {
    super.initState();
    ref.read(analyticsProvider).screen(_names[widget.shell.currentIndex]);
  }

  static const _items = AppShellItems.items;

  StatefulNavigationShell get shell => widget.shell;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    // A new high-value card combo: a quiet dot on the Cards tab.
    final newCombos = ref.watch(newHighValueCombosProvider).isNotEmpty;
    // A capture arrived (SMS, wallet tap, Shortcut): refresh and celebrate.
    ref.listen(captureOutcomesProvider, (_, next) {
      final o = next.value;
      if (o != null) onCaptured(context, ref, o);
    });
    // Back from Budget, Cards, Splits or Wealth goes to Home first; only Home
    // lets the system close the app.
    return PopScope(
      canPop: shell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) shell.goBranch(0);
      },
      // The floating "+" is drawn over the whole app, not here. An invisible
      // stand-in in the floating-button slot, the same height and in the same
      // corner, makes the Scaffold lay every floating snackbar out above it,
      // so Undo is never under the "+".
      child: ValueListenableBuilder<double?>(
        valueListenable: assistantButtonClearance,
        builder: (context, clearance, _) => Scaffold(
          extendBody: true,
          floatingActionButton: clearance == null
              ? null
              : IgnorePointer(
                  child: ExcludeSemantics(
                    child: SizedBox(
                      key: const Key('assistant_button_clearance'),
                      width: Space.lg,
                      height: clearance,
                    ),
                  ),
                ),
          floatingActionButtonAnimator:
              FloatingActionButtonAnimator.noAnimation,
          body: TipDock(
            current: TipTab.values[shell.currentIndex],
            bottomInset:
                AppShellItems.barHeight(context) +
                MediaQuery.viewPaddingOf(context).bottom,
            child: shell,
          ),
          bottomNavigationBar: ClipRect(
            child: Container(
              decoration: BoxDecoration(
                color: c.bg,
                border: Border(top: BorderSide(color: c.border, width: 0.5)),
              ),
              child: SafeArea(
                top: false,
                // Large text grows the labels (to 1.3x) and the bar with
                // them, instead of being clamped flat at 1.0.
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: SizedBox(
                    height: AppShellItems.barHeight(context),
                    child: Row(
                      children: [
                        for (var i = 0; i < _items.length; i++) ...[
                          Expanded(
                            child: _NavItem(
                              index: i,
                              icon: shell.currentIndex == i
                                  ? _items[i].$1
                                  : _items[i].$2,
                              label: _items[i].$3,
                              selected: shell.currentIndex == i,
                              badge: i == 2 && newCombos,
                              onTap: () {
                                if (i != shell.currentIndex) {
                                  Haptics.tap();
                                  ref.read(analyticsProvider).screen(_names[i]);
                                }
                                shell.goBranch(
                                  i,
                                  initialLocation: i == shell.currentIndex,
                                );
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppShellItems {
  const AppShellItems._();

  /// The tab bar's height above the home indicator. Large text grows it
  /// (to 1.3x), so anything that sits above the bar (the floating "+",
  /// the first-visit tip) asks here instead of assuming 56.
  static double barHeight(BuildContext context) =>
      56 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3);

  /// Bottom padding a tab's scroll view needs so its last row can scroll
  /// clear of the tab bar and the floating pill above it (56 tall, a
  /// Space.lg gap on each side). The old flat 120 left the last rows
  /// permanently under the pill: bar 56 + gap 16 + pill 56 + air 16 = 144
  /// before the home indicator, and more at large text.
  static double scrollClearance(BuildContext context) =>
      MediaQuery.viewPaddingOf(context).bottom +
      barHeight(context) +
      Space.lg +
      56 +
      Space.lg;

  static const items = [
    (Icons.home_rounded, Icons.home_outlined, 'Home'),
    (Icons.pie_chart_rounded, Icons.pie_chart_outline_rounded, 'Budget'),
    (Icons.credit_card_rounded, Icons.credit_card_outlined, 'Cards'),
    (Icons.people_rounded, Icons.people_outline_rounded, 'Splits'),
    (Icons.show_chart_rounded, Icons.trending_up_rounded, 'Wealth'),
  ];
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.index,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge = false,
  });
  final bool badge;
  final int index;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final color = selected ? c.textPrimary : c.textTertiary;
    return Semantics(
      button: true,
      selected: selected,
      // Said once ("Home", not "Home, Home"), with the dot as words.
      label: badge ? '$label, something new' : label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedSwitcher(
                  duration: Motion.fast,
                  child: Icon(
                    icon,
                    key: ValueKey(icon),
                    size: 24,
                    color: color,
                  ),
                ),
                if (badge)
                  Positioned(
                    top: -1,
                    right: -2,
                    child: Container(
                      key: const Key('nav_badge_cards'),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: c.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: context.tt.labelSmall!.copyWith(
                color: color,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
