import 'dart:ui' show ImageFilter;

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

  /// The glass capsule slides away while the page scrolls down and returns
  /// on scroll-up or when scrolling stops, like the split pill above it.
  bool _navHidden = false;

  bool _onScroll(ScrollNotification n) {
    if (MediaQuery.disableAnimationsOf(context)) return false;
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0;
      if (delta > 6 && n.metrics.pixels > 48 && !_navHidden) {
        setState(() => _navHidden = true);
      } else if (delta < -6 && _navHidden) {
        setState(() => _navHidden = false);
      }
    } else if (n is ScrollEndNotification && _navHidden) {
      setState(() => _navHidden = false);
    }
    return false;
  }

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
    // Reduced motion: capsule never hides on scroll (see _onScroll) and
    // any state change snaps instead of sliding/fading.
    final navMotion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Motion.fast;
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
          body: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: TipDock(
              current: TipTab.values[shell.currentIndex],
              bottomInset:
                  AppShellItems.barHeight(context) +
                  MediaQuery.viewPaddingOf(context).bottom,
              child: shell,
            ),
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppShellItems.sideGap,
                0,
                AppShellItems.sideGap,
                AppShellItems.bottomGap,
              ),
              child: IgnorePointer(
                ignoring: _navHidden,
                child: ExcludeSemantics(
                  excluding: _navHidden,
                  child: AnimatedSlide(
                    duration: navMotion,
                    curve: Curves.easeOut,
                    offset: _navHidden ? const Offset(0, 1.8) : Offset.zero,
                    child: AnimatedOpacity(
                      duration: navMotion,
                      opacity: _navHidden ? 0 : 1,
                      child: DecoratedBox(
                        key: const Key('glass_nav_bar'),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(32),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: c.isDark ? 0.45 : 0.14,
                              ),
                              blurRadius: 24,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(32),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                            child: Container(
                              height: AppShellItems.capsuleHeight(context),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(32),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    c.surface.withValues(
                                      alpha: AppShellItems.glassAlphaTop,
                                    ),
                                    c.surface.withValues(
                                      alpha: AppShellItems.glassAlphaBottom,
                                    ),
                                  ],
                                ),
                                border: Border.all(
                                  color: c.isDark
                                      ? Colors.white.withValues(alpha: 0.14)
                                      : Colors.white.withValues(alpha: 0.65),
                                ),
                              ),
                              child: MediaQuery.withClampedTextScaling(
                                maxScaleFactor: 1.3,
                                child: Row(
                                  children: [
                                    for (var i = 0; i < _items.length; i++)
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
                                              ref
                                                  .read(analyticsProvider)
                                                  .screen(_names[i]);
                                            }
                                            shell.goBranch(
                                              i,
                                              initialLocation:
                                                  i == shell.currentIndex,
                                            );
                                          },
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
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

  /// Floating curved-glass capsule geometry. The capsule hovers [bottomGap]
  /// above the home indicator with [sideGap] of air on each side, so page
  /// content scrolls under the blur instead of ending at a flat bar.
  static const sideGap = 16.0;
  static const bottomGap = 10.0;

  /// Glass fill opacity, top (highlight) to bottom. Kept high enough that
  /// primary/secondary label ink stays WCAG AA even composited over pure
  /// black or white content scrolling underneath; guarded by
  /// test/design/glass_nav_test.dart.
  static const glassAlphaTop = 0.88;
  static const glassAlphaBottom = 0.84;

  static double capsuleHeight(BuildContext context) =>
      64 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3);

  /// Total height the capsule occupies above the home indicator. Anything
  /// that sits above the bar (the split pill, the first-visit tip) asks
  /// here instead of assuming a number, so nothing ever overlaps it.
  static double barHeight(BuildContext context) =>
      capsuleHeight(context) + bottomGap;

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
    final navMotion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Motion.fast;
    final hue = c.tabAccent(PulseTab.values[index]);
    final color = selected ? c.textPrimary : c.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      // Said once ("Home", not "Home, Home"), with the dot as words.
      label: badge ? '$label, something new' : label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: navMotion,
          curve: Curves.easeOut,
          margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            color: selected
                ? hue.withValues(alpha: c.isDark ? 0.22 : 0.14)
                : Colors.transparent,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedSwitcher(
                    duration: navMotion,
                    child: Icon(
                      icon,
                      key: ValueKey(icon),
                      size: 24,
                      color: selected ? hue : color,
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
                maxLines: 1,
                style: context.tt.labelSmall!.copyWith(
                  color: color,
                  // Single-line label: tight leading keeps icon+label
                  // inside the selected pill at every font metric.
                  height: 1,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
