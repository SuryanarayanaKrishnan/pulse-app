import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/router/modal_tracker.dart';
import '../../core/theme/tokens.dart';
import '../auth/session.dart';
import '../coach/coach.dart' show CoachHost, coachOpen;
import '../coach/coach_progress.dart';
import 'intro/intro_registry.dart' show introById;
import 'intro/intro_replay.dart';
import 'intro/intro_scheduler.dart';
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
  const TipState({this.targets = const {}, this.shown, this.touched});
  final Map<TipTab, int> targets;
  final TipTab? shown;

  /// The tip taken down because the person touched the thing it marks.
  final TipTab? touched;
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

  /// The person touched the thing [t]'s tip marks: the tip goes, and
  /// [TipDock] records that they found it.
  void touch(TipTab t) {
    if (state.shown != t) return;
    state = TipState(targets: state.targets, touched: t);
  }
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
      onPointerDown: (_) => _ctl.touch(_tab),
      child: widget.child,
    );
  }
}

/// How a tip on screen went away, for what the scheduler records.
enum _TipEnd {
  /// The person moved on (another tab, a sheet over it) or it timed out:
  /// the slot goes back; it counts as seen only if it was on screen 3 s.
  left,

  /// Closed with its close button or a tap on the strip.
  dismissed,

  /// The person touched the thing it marks, or asked to be shown around:
  /// they found it, and it never comes back.
  tapped,
}

/// Hosts the app body and, when a tip is due, a slim card between the body
/// and the tab bar. The card takes its own space (the body shrinks to make
/// room), so it can never cover content, and it points at its tab.
///
/// Tips are light intros on the intro scheduler (#664): one intro at a
/// time, never over a walkthrough, sheet or important prompt, and never in
/// the demo or before setup. A tab whose first-visit walkthrough is about
/// to start leaves it to the walkthrough (which covers the tip). Otherwise
/// the tip shows, with "Show me around" when the tab has a walkthrough:
/// that is how a walkthrough refused for this session is offered, and how
/// a seen one is re-introduced.
///
/// A tip counts as seen only once it has been on screen for [seenAfter]
/// (a tip taken down sooner shows again on the next visit), it hides after
/// [visibleFor] on screen, and while a screen reader is on it stays until
/// the person closes it or moves on.
class TipDock extends ConsumerStatefulWidget {
  const TipDock({
    super.key,
    required this.current,
    required this.child,
    this.bottomInset = 0,
    this.delay = const Duration(milliseconds: 900),
    this.visibleFor = const Duration(seconds: 10),
    this.seenAfter = const Duration(seconds: 3),
  });

  /// The tab in front (its index is its slot in the tab bar).
  final TipTab current;
  final Widget child;

  /// Height of the tab bar drawn over the bottom of the body.
  final double bottomInset;
  final Duration delay;
  final Duration visibleFor;
  final Duration seenAfter;

  @override
  ConsumerState<TipDock> createState() => _TipDockState();
}

class _TipDockState extends ConsumerState<TipDock> {
  static const _tick = Duration(milliseconds: 250);

  Timer? _wait;
  TipTab? _waitingFor;
  Timer? _ticker;

  /// The tip this dock put up, the scheduler slot it holds, whether it has
  /// counted as seen, and how long it has been on screen.
  TipTab? _up;
  String? _id;
  bool _counted = false;
  Duration _onScreenFor = Duration.zero;
  bool _offerTour = false;

  /// The tab whose tip went because the person touched the page under it
  /// before it could be read: it stays away for the rest of this visit
  /// (it would only get in the way again) and comes back on the next.
  TipTab? _quietOn;

  late final IntroController _intros = ref.read(introProvider.notifier);
  ValueListenable<int>? _modals;

  @override
  void initState() {
    super.initState();
    coachOpen.addListener(_kick);
    final modals = ModalTracker.openCount;
    modals?.addListener(_kick);
    _modals = modals;
  }

  /// Something that may hold a tip back changed (a walkthrough or sheet
  /// opened or closed): look again once the change has settled.
  void _kick() => Future.microtask(_sync);

  CoachScreen? _screenOf(TipTab t) => CoachScreen.byKey(t.key);

  bool _mayAsk(TipTab t) =>
      // The demo has its own line per tab (the demo bar); the tips wait for
      // the person's own money, so they are not used up on sample data.
      !ref.read(sessionProvider).demo &&
      ref.read(tipControllerProvider).hasTarget(t);

  /// The tab's first-visit walkthrough is about to start (or may, once
  /// what it waits on has loaded): the tip leaves it the screen. Without
  /// this the tip showed first and the walkthrough opened over it (#438).
  bool _walkthroughFirst(TipTab t) {
    final screen = _screenOf(t);
    if (screen == null) return false;
    final intro = introById(screen.introId, ref.read(introRegistryProvider));
    if (intro == null || !intro.firstVisit) return false;
    final tour = ref.read(tourProgressProvider);
    if (!tour.loaded) return true;
    if (!tour.tourSeen) return false;
    final s = ref.read(sessionProvider);
    if (s.demo || s.mustSignIn || !s.connected) return false;
    // Nothing for it to point at (an empty screen): it will not start.
    if (!CoachHost.canShowAround(screen)) return false;
    final d = _intros.peek(IntroRequest.forIntro(intro.id, screen: t.path));
    return d.granted || d.outcome == IntroOutcome.loading;
  }

  void _sync() {
    if (!mounted) return;
    final current = widget.current;
    if (_up != null && _up != current) _takeDown(_TipEnd.left);
    if (_up != null) {
      // A replay the person asked for, or a new session, took the slot.
      if (_intros.lock.introId != _id) {
        _takeDown(_TipEnd.left);
      } else {
        // Asked for again while it is up: it already is.
        ref.read(introReplayProvider.notifier).take(current.introId);
      }
      return;
    }
    if (_waitingFor != null && _waitingFor != current) {
      _wait?.cancel();
      _waitingFor = null;
    }
    if (_quietOn != null && _quietOn != current) _quietOn = null;
    // Settings > Tips and walkthroughs asked to see this tab's tip again
    // ("Show me", #667): no wait, and no walkthrough first.
    if (ref.read(introReplayProvider.notifier).isPending(current.introId)) {
      if (_mayAsk(current)) {
        _wait?.cancel();
        _waitingFor = null;
        _tryShow(current, prompted: true);
      }
      return;
    }
    if (_quietOn == current) return;
    if (_waitingFor != null || !_mayAsk(current)) return;
    _waitingFor = current;
    _wait = Timer(widget.delay, () {
      _waitingFor = null;
      _tryShow(current);
    });
  }

  void _tryShow(TipTab t, {bool prompted = false}) {
    if (!mounted || t != widget.current || _up != null || !_mayAsk(t)) return;
    if (!prompted && _walkthroughFirst(t)) return;
    final pick = _intros.requestSlot(
      prompted
          ? IntroRequest.replay(t.introId, screen: t.path)
          : IntroRequest.forIntro(
              t.introId,
              screen: t.path,
              covered: introCovered(context),
            ),
    );
    if (pick == null) return;
    if (prompted) ref.read(introReplayProvider.notifier).take(t.introId);
    final screen = _screenOf(t);
    _up = t;
    _id = pick.id;
    _counted = false;
    _onScreenFor = Duration.zero;
    _offerTour = screen != null && CoachHost.canShowAround(screen);
    _ticker?.cancel();
    _ticker = Timer.periodic(_tick, (_) => _onTick());
    ref.read(tipControllerProvider.notifier).show(t);
  }

  /// On screen means: its tab in front, nothing over it, no walkthrough.
  bool get _onScreen =>
      _up == widget.current &&
      _intros.lock.introId == _id &&
      ModalTracker.openNow == 0 &&
      coachOpen.value == 0 &&
      !introCovered(context);

  void _onTick() {
    if (!mounted || _up == null) {
      _ticker?.cancel();
      return;
    }
    if (!_onScreen) {
      // Not seen yet: it goes, and shows again when the screen is clear. A
      // seen tip only waits (its time on screen pauses).
      if (!_counted) _takeDown(_TipEnd.left);
      return;
    }
    _onScreenFor += _tick;
    if (!_counted && _onScreenFor >= widget.seenAfter) _count();
    if (_counted &&
        _onScreenFor >= widget.visibleFor &&
        !MediaQuery.accessibleNavigationOf(context)) {
      _takeDown(_TipEnd.left);
    }
  }

  void _count() {
    final id = _id;
    if (id == null || _counted) return;
    _counted = true;
    _intros.markShown(id);
  }

  void _takeDown(_TipEnd end) {
    _ticker?.cancel();
    _ticker = null;
    final id = _id;
    final counted = _counted;
    _up = null;
    _id = null;
    _counted = false;
    if (ref.read(tipControllerProvider).shown != null) {
      ref.read(tipControllerProvider.notifier).hide();
    }
    if (id == null) return;
    switch (end) {
      case _TipEnd.left:
        _intros.release(id);
      case _TipEnd.dismissed:
        // Read and waved away, however quickly.
        if (!counted) _intros.markShown(id);
        _intros.markDismissed(id);
      case _TipEnd.tapped:
        if (!counted) _intros.markShown(id);
        _intros.markTapped(id);
    }
  }

  /// The tip went away from outside the dock: its target was touched, or a
  /// walkthrough took its place.
  void _onTipState(TipState? prev, TipState next) {
    final up = _up;
    if (up == null || prev?.shown != up || next.shown == up) return;
    // Touched once on screen long enough to read: found it. Sooner (a
    // scroll that started on it): it shows again next time.
    final found = next.touched == up && _counted;
    final id = _id;
    _ticker?.cancel();
    _up = null; // already hidden: do not hide it twice
    _id = null;
    _counted = false;
    if (id == null) return;
    if (found) {
      _intros.markTapped(id);
    } else {
      _quietOn = up;
      _intros.release(id);
    }
  }

  void _dismiss() => _takeDown(_TipEnd.dismissed);

  void _showAround() {
    final t = _up;
    if (t == null) return;
    final screen = _screenOf(t);
    _takeDown(_TipEnd.tapped);
    if (screen != null) CoachHost.showAround(screen);
  }

  @override
  void didUpdateWidget(TipDock old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void dispose() {
    coachOpen.removeListener(_kick);
    _modals?.removeListener(_kick);
    _wait?.cancel();
    _ticker?.cancel();
    final id = _id;
    if (id != null) _intros.release(id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(tipControllerProvider);
    ref.listen(tipControllerProvider, _onTipState);
    // Look again when the scheduler, the tour or the session changes (a
    // walkthrough closed, records loaded, setup finished).
    ref.listen(introProvider, (_, _) => _sync());
    ref.listen(tourProgressProvider, (_, _) => _sync());
    ref.listen(sessionProvider, (_, _) => _sync());
    ref.listen(introReplayProvider, (_, _) => _sync());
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
                  onDismiss: _dismiss,
                  onShowAround: _offerTour && shown == _up ? _showAround : null,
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
    this.onShowAround,
  });
  final String text;
  final int slot, slots;
  final VoidCallback onDismiss;

  /// Starts the tab's walkthrough; null when it has none to offer.
  final VoidCallback? onShowAround;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final bg = c.isDark ? c.surfaceElevated : c.textPrimary;
    final fg = c.isDark ? c.textPrimary : c.bg;
    // Capped so at large system text the tip stays a slim strip above the
    // tabs and the page keeps its room; it is also read aloud in full.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final showAround = onShowAround;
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
                      padding: EdgeInsets.fromLTRB(
                        Space.lg,
                        Space.sm,
                        Space.lg,
                        showAround == null ? Space.sm : 0,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(Radii.md),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  text,
                                  textScaler: scaler,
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
                          if (showAround != null)
                            _ShowAroundButton(
                              onTap: showAround,
                              scaler: scaler,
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

/// "Show me around": starts the tab's walkthrough. A pill like the
/// walkthrough's own Next button, 48 tall to tap.
class _ShowAroundButton extends StatelessWidget {
  const _ShowAroundButton({required this.onTap, required this.scaler});
  final VoidCallback onTap;
  final TextScaler scaler;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      container: true,
      button: true,
      label: 'Show me around',
      hint: 'Starts the walkthrough of this screen',
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        key: const Key('tab_tip_show_around'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.md,
                vertical: Space.xs + 2,
              ),
              decoration: BoxDecoration(
                color: c.accent,
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.tour_outlined, size: 16, color: c.onAccent),
                  const SizedBox(width: Space.xs),
                  Flexible(
                    child: Text(
                      'Show me around',
                      textScaler: scaler,
                      style: context.tt.labelLarge!.copyWith(
                        color: c.onAccent,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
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
