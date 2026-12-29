import 'dart:async';

import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../auth/session.dart';
import '../coach/coach_progress.dart';
import 'tour_progress.dart';

/// The one line of copy for each tab's first-visit tip.
const tabTipCopy = {
  TipTab.home: 'Tap your number to see exactly how it is worked out.',
  TipTab.budget:
      'All payments, recurring bills and reports are one tap under the title.',
  TipTab.cards:
      'Before you pay, tap Which card should I use. We name the best card.',
  TipTab.splits: 'Add an expense in a few taps. Settling up is one more.',
  TipTab.wealth: 'Add gold, funds, property or loans. It all counts here.',
};

/// Which tips have a target on screen, and which one (at most one) is showing.
@immutable
class TipState {
  const TipState({this.targets = const {}, this.shown});
  final Map<TipTab, int> targets;
  final TipTab? shown;
  bool hasTarget(TipTab t) => (targets[t] ?? 0) > 0;
}

class TipController extends Notifier<TipState> {
  @override
  TipState build() => const TipState();

  void register(TipTab t) => state = TipState(
    targets: {...state.targets, t: (state.targets[t] ?? 0) + 1},
    shown: state.shown,
  );

  void unregister(TipTab t) {
    final n = (state.targets[t] ?? 0) - 1;
    final m = {...state.targets};
    if (n <= 0) {
      m.remove(t);
    } else {
      m[t] = n;
    }
    state = TipState(targets: m, shown: state.shown);
  }

  void show(TipTab t) => state = TipState(targets: state.targets, shown: t);
  void hide() => state = TipState(targets: state.targets);
}

final tipControllerProvider = NotifierProvider<TipController, TipState>(
  TipController.new,
);

/// Marks the one most useful thing on a tab. It only registers that the thing
/// is on screen; the tip itself is shown by [TipDock] in the app shell, so it
/// never floats over content. Touching the marked thing dismisses the tip and
/// is never blocked.
class TabTip extends ConsumerStatefulWidget {
  const TabTip({super.key, required this.tab, required this.child});
  final TipTab tab;
  final Widget child;

  @override
  ConsumerState<TabTip> createState() => _TabTipState();
}

class _TabTipState extends ConsumerState<TabTip> {
  late final TipController _ctl = ref.read(tipControllerProvider.notifier);
  late final TipTab _tab = widget.tab;
  Timer? _reveal;
  bool _routed = false;

  /// The tip docks above the tab bar and the page above it shrinks, so on
  /// a small phone or at large text the thing it points at can end up
  /// below the fold, behind the tip. Once the dock has made its room,
  /// scroll just enough that the marked thing comes into view above it. It
  /// looks again a few times while the tip is up, since the page may still
  /// be filling in (cards and payments load after the tip is due), and
  /// stops for good at the first touch: the page never moves under a
  /// finger or while the "+" menu is open.
  void _revealWhenShown(TipState? prev, TipState next) {
    if (next.shown != _tab || prev?.shown == _tab) return;
    _stopReveal();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onAnyPointer);
    _routed = true;
    var tries = 0;
    _reveal = Timer.periodic(Motion.base + const Duration(milliseconds: 80), (
      _,
    ) {
      if (!mounted ||
          ++tries > 5 ||
          ref.read(tipControllerProvider).shown != _tab) {
        _stopReveal();
        return;
      }
      _revealOnce();
    });
  }

  void _onAnyPointer(PointerEvent e) {
    if (e is PointerDownEvent) _stopReveal();
  }

  void _stopReveal() {
    _reveal?.cancel();
    _reveal = null;
    if (_routed) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onAnyPointer);
      _routed = false;
    }
  }

  void _revealOnce() {
    final view = Scrollable.maybeOf(context)?.context.findRenderObject();
    final me = context.findRenderObject();
    if (view is! RenderBox || me is! RenderBox) return;
    if (!view.hasSize || !me.hasSize || !me.attached) return;
    final port = view.localToGlobal(Offset.zero) & view.size;
    final mine = me.localToGlobal(Offset.zero) & me.size;
    // Mostly in view already (Home's number card, whose number is at its
    // top): leave the page where it is. Only a target the dock has pushed
    // (mostly) out of sight is brought up.
    final shown = mine.intersect(port);
    final seen = shown.isEmpty || shown.height < 0 ? 0.0 : shown.height;
    final need = mine.height < port.height ? mine.height : port.height;
    if (seen >= need * .6) return;
    Scrollable.ensureVisible(
      context,
      // Fits: just bring its bottom up above the tip. Taller than the room
      // left: bring its top, where the title or number is, into view.
      alignmentPolicy: mine.height <= port.height
          ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
          : ScrollPositionAlignmentPolicy.explicit,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Motion.base,
      curve: Motion.curve,
    );
  }

  @override
  void initState() {
    super.initState();
    // Providers must not change while the tree is building.
    Future.microtask(() {
      if (mounted) _ctl.register(_tab);
    });
  }

  @override
  void dispose() {
    _stopReveal();
    final c = _ctl;
    final t = _tab;
    Future.microtask(() {
      try {
        c.unregister(t);
      } catch (_) {
        // The scope is already gone.
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tipControllerProvider, _revealWhenShown);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (ref.read(tipControllerProvider).shown == _tab) _ctl.hide();
      },
      child: widget.child,
    );
  }
}

/// Hosts the app body and, when a tip is due, a slim card between the body
/// and the tab bar. The card takes its own space (the body shrinks to make
/// room), so it can never cover content, and it points at its tab.
///
/// One tip at a time: only the tab in front can show its tip, and the others
/// wait until that tab is opened (this session or a later one).
class TipDock extends ConsumerStatefulWidget {
  const TipDock({
    super.key,
    required this.current,
    required this.child,
    this.bottomInset = 0,
    this.delay = const Duration(milliseconds: 900),
    this.visibleFor = const Duration(seconds: 10),
  });

  /// The tab in front (its index is its slot in the tab bar).
  final TipTab current;
  final Widget child;

  /// Height of the tab bar drawn over the bottom of the body.
  final double bottomInset;
  final Duration delay;
  final Duration visibleFor;

  @override
  ConsumerState<TipDock> createState() => _TipDockState();
}

class _TipDockState extends ConsumerState<TipDock> {
  Timer? _wait;
  Timer? _hide;
  TipTab? _waitingFor;

  bool _eligible(TipTab t) {
    final p = ref.read(tourProgressProvider);
    // The demo has its own line per tab (the demo bar); the tips wait for
    // the person's own money, so they are not used up on sample data.
    if (ref.read(sessionProvider).demo) return false;
    // One teaching card at a time (#438): the first-visit walkthrough
    // replaces this tip, so while it is still due (tour seen, walkthrough
    // unseen) — or while we do not know yet — the tip waits. Without this
    // the tip showed first and the walkthrough opened over it on Budget
    // and Splits whenever coach progress loaded after the tip's delay.
    final coach = ref.read(coachProgressProvider);
    if (!coach.loaded) return false;
    final screen = CoachScreen.values.where((s) => s.key == t.key).firstOrNull;
    if (p.tourSeen && screen != null && !coach.isSeen(screen)) return false;
    return p.loaded &&
        !p.tipSeen(t) &&
        ref.read(tipControllerProvider).hasTarget(t);
  }

  void _sync() {
    if (!mounted) return;
    final shown = ref.read(tipControllerProvider).shown;
    if (shown != null && shown != widget.current) {
      _clear();
      return;
    }
    if (shown == null) {
      _hide?.cancel();
      if (_waitingFor != null && _waitingFor != widget.current) {
        _wait?.cancel();
        _waitingFor = null;
      }
      if (_waitingFor == null && _eligible(widget.current)) {
        final t = widget.current;
        _waitingFor = t;
        _wait = Timer(widget.delay, () {
          _waitingFor = null;
          if (!mounted || t != widget.current || !_eligible(t)) return;
          ref.read(tourProgressProvider.notifier).markTipSeen(t);
          ref.read(tipControllerProvider.notifier).show(t);
          _hide = Timer(widget.visibleFor, _dismiss);
        });
      }
    }
  }

  void _clear() {
    _hide?.cancel();
    ref.read(tipControllerProvider.notifier).hide();
  }

  void _dismiss() {
    if (mounted) _clear();
  }

  @override
  void didUpdateWidget(TipDock old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void dispose() {
    _wait?.cancel();
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(tipControllerProvider);
    ref.watch(tourProgressProvider);
    // Re-check eligibility once coach progress lands (#438).
    ref.watch(coachProgressProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
    final reduced = MediaQuery.disableAnimationsOf(context);
    final shown = state.shown;
    final dock = SizedBox(
      width: double.infinity,
      child: shown == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _TipCard(
                  key: ValueKey(shown),
                  text: tabTipCopy[shown]!,
                  slot: TipTab.values.indexOf(shown),
                  slots: TipTab.values.length,
                  onDismiss: _clear,
                ),
                // Reserve the floating pill's band (56 tall, Space.lg above
                // the tab bar, Space.sm of air) under the tip card, so the
                // pill keeps its corner below the tip instead of being
                // lifted over the page content — and stays mounted while
                // the tip shows, so Add/Ask/Say never vanish mid-flow.
                SizedBox(height: widget.bottomInset + 56 + Space.lg + Space.sm),
              ],
            ),
    );
    return Column(
      children: [
        Expanded(child: widget.child),
        if (reduced)
          dock
        else
          AnimatedSize(
            duration: Motion.base,
            curve: Motion.curve,
            alignment: Alignment.bottomCenter,
            child: dock,
          ),
      ],
    );
  }
}

class _TipCard extends StatelessWidget {
  const _TipCard({
    super.key,
    required this.text,
    required this.slot,
    required this.slots,
    required this.onDismiss,
  });
  final String text;
  final int slot, slots;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final bg = c.isDark ? c.surfaceElevated : c.textPrimary;
    final fg = c.isDark ? c.textPrimary : c.bg;
    return Material(
      type: MaterialType.transparency,
      child: Semantics(
        liveRegion: true,
        container: true,
        label: 'Tip',
        child: GestureDetector(
          key: const Key('tab_tip'),
          behavior: HitTestBehavior.opaque,
          onTap: onDismiss,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final cx = box.maxWidth * (slot + .5) / slots;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.lg,
                        vertical: Space.sm,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(Radii.md),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            // Capped so at large system text the tip stays
                            // a slim strip above the tabs and the page keeps
                            // its room; it is also read aloud in full.
                            child: Text(
                              text,
                              textScaler: MediaQuery.textScalerOf(context)
                                  .clamp(maxScaleFactor: 1.3),
                              style: context.tt.bodySmall!.copyWith(
                                color: fg,
                                fontSize: 14,
                                height: 1.3,
                              ),
                            ),
                          ),
                          const SizedBox(width: Space.md),
                          Icon(
                            Icons.close_rounded,
                            size: 16,
                            semanticLabel: 'Dismiss tip',
                            color: fg.withValues(alpha: .6),
                          ),
                        ],
                      ),
                    ),
                    // Points down at this tab in the bar below.
                    SizedBox(
                      height: 7,
                      width: double.infinity,
                      child: CustomPaint(painter: _Nub(bg, cx - 7)),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Nub extends CustomPainter {
  _Nub(this.color, this.left);
  final Color color;
  final double left;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(left, 0)
      ..lineTo(left + 7, size.height)
      ..lineTo(left + 14, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Nub old) => old.color != color || old.left != left;
}
