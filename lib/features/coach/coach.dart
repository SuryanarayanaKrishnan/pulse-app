import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/haptics.dart';
import '../../core/widgets/pressable.dart';
import '../../data/providers.dart';
import '../auth/session.dart';
import '../tour/intro/intro_registry.dart' show introById;
import '../tour/intro/intro_replay.dart';
import '../tour/intro/intro_scheduler.dart';
import '../tour/tab_tip.dart' show tipControllerProvider;
import '../tour/tour_progress.dart';
import 'coach_copy.dart';
import 'coach_pack.dart';
import 'coach_progress.dart';

export 'coach_copy.dart';
export 'coach_progress.dart';

/// What a screen shares with its [CoachTarget]s and its help button.
class _CoachScope extends InheritedWidget {
  const _CoachScope({required this.host, required super.child});
  final _CoachHostState host;
  @override
  bool updateShouldNotify(_CoachScope old) => false;
}

/// How many walkthroughs are on screen. The floating Add and Ask buttons sit
/// above every route, so they hide while one is: otherwise they float over
/// the walkthrough's dimmed layer, and tapping one opens a sheet underneath
/// it that nothing can reach.
final coachOpen = ValueNotifier<int>(0);

/// Counts one walkthrough down. Deferred: it can be called while the tree is
/// being torn down (a screen disposed mid-walkthrough), when listeners may
/// not rebuild.
void _coachClosed() => Future.microtask(() {
  if (coachOpen.value > 0) coachOpen.value--;
});

/// Every mounted [CoachHost], newest last, so a tab tip in the app shell can
/// start the walkthrough of the tab in front ("Show me around").
final _hosts = <_CoachHostState>[];

/// Wraps a screen so it can run its walkthrough.
///
/// One walkthrough per session (#664): on a screen's first visit the host
/// asks the intro scheduler for the blocking slot and starts only when it is
/// granted. When it is not (this session already had its walkthrough, or
/// today's are used), nothing dims the screen: the tab's tip shows instead,
/// with a "Show me around" button that starts this walkthrough on request.
/// A walkthrough is never re-run by itself; its re-introduction is that tab
/// tip. The Capture and Plus walkthroughs only run on request.
///
/// It can be replayed from the tab tip, from Search ("Show me around this
/// screen") or from Settings, and is skippable at any point.
class CoachHost extends ConsumerStatefulWidget {
  const CoachHost({
    super.key,
    required this.screen,
    required this.child,
    this.delay = const Duration(milliseconds: 700),
  });
  final CoachScreen screen;
  final Widget child;
  final Duration delay;

  /// Replays the walkthrough of the screen around [context], if it has one
  /// (the person asked).
  static bool replay(BuildContext context) {
    final s = context.getInheritedWidgetOfExactType<_CoachScope>();
    if (s == null) return false;
    s.host._start(prompted: true);
    return true;
  }

  static bool isAvailable(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_CoachScope>() != null;

  /// Whether [screen]'s walkthrough can start on request now: its screen is
  /// in front with at least one of its steps' targets on it.
  static bool canShowAround(CoachScreen screen) => _hostFor(screen) != null;

  /// Starts [screen]'s walkthrough because the person asked ("Show me
  /// around" on its tab tip). False when its screen is not in front.
  static bool showAround(CoachScreen screen) {
    final h = _hostFor(screen);
    if (h == null) return false;
    return h._start(prompted: true);
  }

  static _CoachHostState? _hostFor(CoachScreen screen) {
    for (final h in _hosts.reversed) {
      if (h.widget.screen == screen && h._visible && h._steps().isNotEmpty) {
        return h;
      }
    }
    return null;
  }

  @override
  ConsumerState<CoachHost> createState() => _CoachHostState();
}

class _CoachHostState extends ConsumerState<CoachHost> {
  final _keys = <String, GlobalKey>{};
  Timer? _timer;
  Timer? _replayTimer;
  OverlayEntry? _entry;
  bool _scheduled = false;

  /// The scheduler's slot this host holds (reserved, or the walkthrough on
  /// screen), to give back however the walkthrough ends.
  bool _holding = false;
  late final IntroController _intros = ref.read(introProvider.notifier);

  GlobalKey keyFor(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  String get _id => widget.screen.introId;

  TipTab? get _tipTab {
    for (final t in TipTab.values) {
      if (t.key == widget.screen.key) return t;
    }
    return null;
  }

  bool get _visible =>
      mounted &&
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  /// The steps whose targets are on screen now.
  List<(CoachStep, GlobalKey)> _steps() => [
    for (final s in coachStepsFor(
      widget.screen,
      ref.read(contentPacksProvider).pack('walkthrough'),
    ))
      if (_keys[s.id]?.currentContext != null) (s, _keys[s.id]!),
  ];

  /// Starts the first-visit walkthrough when the scheduler grants the
  /// blocking slot. Asked again on later frames and whenever the scheduler
  /// changes, so a walkthrough held back by an open sheet starts once it
  /// closes; one refused for the session stays refused, and the tab tip
  /// offers it instead.
  void _consider() {
    if (_replayIfAsked()) return;
    if (_scheduled || _entry != null || _holding) return;
    // The person asked to see something else (a tab tip, from Settings):
    // a first-visit walkthrough does not jump in front of it.
    if (ref.read(introReplayProvider.notifier).pending != null) return;
    final intro = introById(_id, ref.read(introRegistryProvider));
    // Not a first-visit walkthrough (Capture, Plus): on request only.
    if (intro == null || !intro.firstVisit) return;
    // The intro tour goes first; never stack the two.
    final tour = ref.read(tourProgressProvider);
    if (!tour.loaded || !tour.tourSeen) return;
    // Like the tab tips, walkthroughs wait for the person's own money, set
    // up (#660). Not in the demo (back from sign-in, the tour is already
    // marked seen), and not in the moment between "Start with my money" and
    // sign-in or setup taking over, when Home is still on screen: started
    // then, the walkthrough was used up behind the setup screen.
    final session = ref.read(sessionProvider);
    if (session.demo || session.mustSignIn || !session.connected) return;
    if (!_visible || _steps().isEmpty) return;
    final pick = _intros.requestSlot(
      IntroRequest.forIntro(
        _id,
        screen: widget.screen.path,
        covered: introCovered(context),
      ),
    );
    if (pick == null) return;
    _holding = true;
    _scheduled = true;
    _timer = Timer(widget.delay, () {
      _scheduled = false;
      if (!_visible || !_start()) _letGo();
    });
  }

  /// Settings asked to show this walkthrough again ("Show me", #667): it
  /// starts once its screen is in front with something to point at, looking
  /// again shortly while the screen fills in. True when a request for it is
  /// pending (nothing else should start meanwhile).
  bool _replayIfAsked() {
    final replays = ref.read(introReplayProvider.notifier);
    if (!replays.isPending(_id)) return false;
    if (_entry != null) {
      replays.take(_id);
      return true;
    }
    if (!_visible || _steps().isEmpty) {
      _replayTimer ??= Timer(const Duration(milliseconds: 200), () {
        _replayTimer = null;
        if (mounted) _consider();
      });
      return true;
    }
    replays.take(_id);
    _start(prompted: true);
    return true;
  }

  /// Gives the slot back without counting anything (not shown).
  void _letGo() {
    if (!_holding) return;
    _holding = false;
    _intros.release(_id);
  }

  /// Opens the walkthrough. Unprompted, it needs the slot [_consider] was
  /// granted; [prompted] (the person asked), it asks for a replay, which
  /// only waits for another walkthrough to close. True when it opened.
  bool _start({bool prompted = false}) {
    if (!mounted || _entry != null) return false;
    final steps = _steps();
    if (prompted) {
      // A first-visit start still waiting gives way to the person's ask.
      _timer?.cancel();
      _scheduled = false;
      if (steps.isEmpty) return false;
      final d = _intros.decide(
        IntroRequest.replay(_id, screen: widget.screen.path),
      );
      if (d.granted) {
        _holding = true;
      } else if (d.outcome == IntroOutcome.introUp) {
        // Another walkthrough is open.
        return false;
      }
      // Records still loading, or a screen the registry does not know: the
      // person asked, so it opens anyway, unrecorded.
    } else if (!_holding || steps.isEmpty) {
      return false;
    }
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) {
      _letGo();
      return false;
    }
    if (_holding) _intros.markShown(_id);
    // The walkthrough says what this tab's one-line tip says: take the tip
    // down if it is up, and count it as seen so the two never stack (#438).
    // It still comes back later as the walkthrough's re-introduction.
    final tab = _tipTab;
    if (tab != null) {
      if (ref.read(tipControllerProvider).shown == tab) {
        ref.read(tipControllerProvider.notifier).hide();
      }
      _intros.markCovered(tab.introId);
    }
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _CoachOverlay(
        steps: steps,
        onClosed: (done) {
          // Already taken down by dispose (the screen went away while the
          // walkthrough was closing): removing it twice is an error.
          if (_entry != entry) return;
          _entry = null;
          _coachClosed();
          entry.remove();
          entry.dispose();
          if (_holding) {
            _holding = false;
            // Skipped: it may be offered again by the tab tip. Finished: it
            // simply frees the slot.
            done ? _intros.release(_id) : _intros.markDismissed(_id);
          }
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
    coachOpen.value++;
    return true;
  }

  @override
  void initState() {
    super.initState();
    _hosts.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _consider();
    });
  }

  @override
  void dispose() {
    _hosts.remove(this);
    _timer?.cancel();
    _replayTimer?.cancel();
    final e = _entry;
    _entry = null;
    if (e != null) {
      _coachClosed();
      e.remove();
      e.dispose();
    }
    // Gone mid-walkthrough or before it started: the slot goes back.
    _letGo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(introProvider, (_, _) => _consider());
    ref.listen(tourProgressProvider, (_, _) => _consider());
    ref.listen(introReplayProvider, (_, _) => _consider());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _consider();
    });
    return _CoachScope(host: this, child: widget.child);
  }
}

/// Marks a control a walkthrough step can point at. Outside a [CoachHost] it
/// does nothing.
class CoachTarget extends StatelessWidget {
  const CoachTarget({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = context.getInheritedWidgetOfExactType<_CoachScope>();
    if (s == null) return child;
    return KeyedSubtree(key: s.host.keyFor(id), child: child);
  }
}

/// The overlay: a dimmed screen with one lit window that glides between
/// targets, and a calm card that says what each one is.
class _CoachOverlay extends StatefulWidget {
  const _CoachOverlay({required this.steps, required this.onClosed});
  final List<(CoachStep, GlobalKey)> steps;

  /// Called once it has faded out: `true` when the person went through to
  /// the end ("Got it"), `false` when they skipped or went back.
  final ValueChanged<bool> onClosed;

  @override
  State<_CoachOverlay> createState() => _CoachOverlayState();
}

class _CoachOverlayState extends State<_CoachOverlay>
    with TickerProviderStateMixin {
  late final _enter = AnimationController(vsync: this, duration: Motion.base);
  late final _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  int _i = -1;
  Rect _from = Rect.zero;
  Rect _to = Rect.zero;
  bool _closing = false;
  bool _busy = false;
  bool _reduced = false;

  bool _entered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _go(0));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    // The fade in waits for this, the first point the reduce-motion setting
    // can be read: with it on, the walkthrough appears without a fade (#665).
    if (!_entered) {
      _entered = true;
      if (_reduced) {
        _enter.value = 1;
      } else {
        _enter.forward();
      }
    } else if (_reduced && _enter.isAnimating && !_closing) {
      _enter.value = 1;
    }
    if (_reduced) {
      _pulse
        ..stop()
        ..value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _move.dispose();
    _pulse.dispose();
    super.dispose();
  }

  Rect get _rect => Rect.lerp(_from, _to, Motion.curve.transform(_move.value))!;

  Future<void> _go(int next) async {
    if (_busy || !mounted) return;
    if (next >= widget.steps.length) return _close(done: true);
    _busy = true;
    final ctx = widget.steps[next].$2.currentContext;
    if (ctx == null) {
      _busy = false;
      return _go(next + 1);
    }
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final bounds = Rect.fromLTRB(
      8,
      pad.top + 4,
      screen.width - 8,
      screen.height - pad.bottom - 4,
    );
    // A target taller than most of the screen (a big tile at large text)
    // leaves no room for the card beside it. Light only its top half,
    // scrolled to the top where its heading is, and leave the rest of the
    // screen for the card, so the card never covers what it is talking
    // about (#665). Targets that leave room are lit whole, as before.
    final tallFrom = bounds.height * .6;
    final maxLit = bounds.height * .5;
    final before = ctx.findRenderObject();
    final tall =
        before is RenderBox &&
        before.hasSize &&
        before.size.height + 16 > tallFrom;
    if (Scrollable.maybeOf(ctx) != null) {
      await Scrollable.ensureVisible(
        ctx,
        alignment: tall ? 0 : .3,
        duration: _reduced ? Duration.zero : const Duration(milliseconds: 320),
        curve: Motion.curve,
      );
    }
    if (!mounted) return;
    // ignore: use_build_context_synchronously
    final box = ctx.findRenderObject();
    if (box is! RenderBox || !box.attached || box.size.isEmpty) {
      _busy = false;
      return _go(next + 1);
    }
    // In the overlay's own coordinates: on a tablet the app is a centred
    // phone-width column, so the overlay does not start at the screen edge.
    final here = context.findRenderObject();
    final at = box.localToGlobal(Offset.zero);
    final origin = here is RenderBox && here.attached
        ? here.globalToLocal(at)
        : at;
    var target = (origin & box.size).inflate(8).intersect(bounds);
    if (target.height > tallFrom) {
      target = Rect.fromLTWH(target.left, target.top, target.width, maxLit);
    }
    setState(() {
      final first = _i < 0;
      _from = first
          ? Rect.fromCenter(center: target.center, width: 0, height: 0)
          : _rect;
      _to = target;
      _i = next;
    });
    _busy = false;
    if (_reduced) {
      _move.value = 1;
    } else {
      _move.forward(from: 0);
    }
  }

  Future<void> _close({bool done = false}) async {
    if (_closing) return;
    _closing = true;
    if (!_reduced) await _enter.reverse();
    if (mounted) widget.onClosed(done);
  }

  /// Android back closes the walkthrough rather than the screen under it or,
  /// on Home, the app (#665). Always handled while the walkthrough is open,
  /// including while it is fading out.
  Future<bool> _onBack() async {
    unawaited(_close());
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (_i < 0) return const SizedBox.shrink();
    final c = context.pc;
    final pad = MediaQuery.paddingOf(context);
    final overlay = FadeTransition(
      opacity: _enter,
      child: Material(
        type: MaterialType.transparency,
        // The walkthrough is its own screen for a screen reader: the dimmed
        // page painted before it is dropped from the semantics tree while it
        // is open, so focus cannot wander into controls that cannot be used
        // (#665).
        child: Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          child: BlockSemantics(
            child: Stack(
              children: [
                // Absorbs touches so the screen underneath cannot be used
                // mid-tour. Nothing in it to announce: the dimmed layer is not
                // a control.
                Positioned.fill(
                  child: ExcludeSemantics(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_move, _pulse]),
                        builder: (_, _) => CustomPaint(
                          painter: _ScrimPainter(
                            rect: _rect,
                            scrim: Colors.black.withValues(
                              alpha: c.isDark ? .72 : .6,
                            ),
                            ring: c.accent.withValues(
                              alpha: .55 + .35 * _pulse.value,
                            ),
                            spread: 2 + 3 * _pulse.value,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _move,
                    builder: (_, child) => _CardPlacer(
                      window: _rect,
                      target: _to,
                      area: EdgeInsets.fromLTRB(
                        Space.gutter,
                        pad.top + 8,
                        Space.gutter,
                        pad.bottom + 8,
                      ),
                      child: child,
                    ),
                    child: AnimatedSwitcher(
                      duration: _reduced ? Duration.zero : Motion.base,
                      switchInCurve: Motion.curve,
                      // Sized by the newest card alone, so the placer
                      // measures the card that is actually showing; the one
                      // fading out is drawn over it without taking room.
                      layoutBuilder: (current, previous) => Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (final p in previous)
                            Positioned(left: 0, right: 0, top: 0, child: p),
                          ?current,
                        ],
                      ),
                      transitionBuilder: (w, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0, .04),
                            end: Offset.zero,
                          ).animate(a),
                          child: w,
                        ),
                      ),
                      child: _card(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // Back closes the walkthrough. The overlay sits in the root overlay,
    // outside every route, so a PopScope here would never be asked; the
    // router's back button dispatcher is, and this takes priority over the
    // screens' own handling while the walkthrough is open.
    final router = Router.maybeOf(context);
    if (router?.backButtonDispatcher == null) return overlay;
    return BackButtonListener(onBackButtonPressed: _onBack, child: overlay);
  }

  /// The card. Its text grows with the system text size up to 1.6x, and
  /// scrolls inside the card when the card would not fit beside the target.
  Widget _card(BuildContext context) {
    final c = context.pc;
    final fg = c.isDark ? c.textPrimary : c.bg;
    final bg = c.isDark ? c.surfaceElevated : c.textPrimary;
    final step = widget.steps[_i].$1;
    final last = _i == widget.steps.length - 1;
    final n = widget.steps.length;
    final dotMotion = _reduced ? Duration.zero : Motion.base;
    return MediaQuery.withClampedTextScaling(
      key: ValueKey(_i),
      maxScaleFactor: 1.6,
      child: Semantics(
        container: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: 'Walkthrough, step ${_i + 1} of $n',
        child: Container(
          key: const Key('coach_card'),
          padding: const EdgeInsets.all(Space.lg),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(Radii.lg),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: _CardScroll(
                  child: MergeSemantics(
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            step.title,
                            style: context.tt.titleMedium!.copyWith(color: fg),
                          ),
                          const SizedBox(height: Space.xs),
                          Text(
                            step.body,
                            style: context.tt.bodyMedium!.copyWith(
                              color: fg.withValues(alpha: .78),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Space.md),
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                overflowSpacing: Space.sm,
                children: [
                  // The dots say where you are; a screen reader hears it in
                  // the card's label instead.
                  ExcludeSemantics(
                    child: Row(
                      key: const Key('coach_dots'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var k = 0; k < n; k++)
                          AnimatedContainer(
                            duration: dotMotion,
                            curve: Motion.curve,
                            margin: const EdgeInsets.only(right: 5),
                            width: k == _i ? 16 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: k == _i
                                  ? c.accent
                                  : fg.withValues(alpha: .25),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // Side by side when they fit; at large text on a narrow
                  // phone Next drops under Skip rather than overflowing.
                  Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: Space.xs,
                    children: [
                      if (!last)
                        _CoachButton(
                          key: const Key('coach_skip'),
                          label: 'Skip',
                          hint: 'Closes the walkthrough',
                          onTap: _close,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.md,
                            ),
                            child: Text(
                              'Skip',
                              style: context.tt.labelLarge!.copyWith(
                                color: fg.withValues(alpha: .6),
                              ),
                            ),
                          ),
                        ),
                      _CoachButton(
                        key: const Key('coach_next'),
                        label: last ? 'Got it' : 'Next',
                        hint: last
                            ? 'Closes the walkthrough'
                            : 'Step ${_i + 2} of $n',
                        onTap: () {
                          Haptics.tap();
                          last ? _close(done: true) : _go(_i + 1);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Space.lg,
                            vertical: Space.md,
                          ),
                          decoration: BoxDecoration(
                            color: c.accent,
                            borderRadius: BorderRadius.circular(Radii.pill),
                          ),
                          child: Text(
                            last ? 'Got it' : 'Next',
                            style: context.tt.labelLarge!.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The card's words, scrolling when the card is capped. Owns its controller
/// so the scrollbar always has the right position to draw, even while two
/// cards cross-fade.
class _CardScroll extends StatefulWidget {
  const _CardScroll({required this.child});
  final Widget child;

  @override
  State<_CardScroll> createState() => _CardScrollState();
}

class _CardScrollState extends State<_CardScroll> {
  final _ctl = ScrollController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: _ctl,
    child: SingleChildScrollView(
      key: const Key('coach_card_scroll'),
      controller: _ctl,
      child: widget.child,
    ),
  );
}

/// A walkthrough button: announced as a button with its label, and at least
/// 48 x 48 to tap.
class _CoachButton extends StatelessWidget {
  const _CoachButton({
    super.key,
    required this.label,
    required this.hint,
    required this.onTap,
    required this.child,
  });
  final String label;
  final String hint;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: label,
    hint: hint,
    onTap: onTap,
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Center(widthFactor: 1, heightFactor: 1, child: child),
      ),
    ),
  );
}

/// Places the walkthrough card beside the lit window. The card is measured
/// rather than assumed to be a fixed height (#665): it goes on the side the
/// target leaves room on (below for targets in the top half, as before),
/// flips to the other side when it only fits there, and when it fits on
/// neither it is capped to the roomier side and its text scrolls, so the
/// card stays on screen and off the target.
class _CardPlacer extends SingleChildRenderObjectWidget {
  const _CardPlacer({
    required this.window,
    required this.target,
    required this.area,
    super.child,
  });

  /// The lit window as drawn this frame (it glides between targets).
  final Rect window;

  /// Where the window settles. Decides the side and the room, so the card
  /// does not reflow while the window moves.
  final Rect target;

  /// Insets from the screen edges the card must stay within.
  final EdgeInsets area;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCardPlacer(window: window, target: target, area: area);

  @override
  void updateRenderObject(BuildContext context, _RenderCardPlacer r) {
    r
      ..window = window
      ..target = target
      ..area = area;
  }
}

class _RenderCardPlacer extends RenderShiftedBox {
  _RenderCardPlacer({
    required this._window,
    required this._target,
    required this._area,
  }) : super(null);

  /// Space between the lit window and the card.
  static const gap = 14.0;

  /// The least height the card is squeezed to: its buttons and a line of
  /// text. Below this, overlapping the target beats an unusable card.
  static const minCard = 120.0;

  Rect _window;
  set window(Rect v) {
    if (v == _window) return;
    _window = v;
    markNeedsLayout();
  }

  Rect _target;
  set target(Rect v) {
    if (v == _target) return;
    _target = v;
    markNeedsLayout();
  }

  EdgeInsets _area;
  set area(EdgeInsets v) {
    if (v == _area) return;
    _area = v;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    final child = this.child;
    if (child == null) return;
    final bounds = _area.deflateRect(Offset.zero & size);
    final width = bounds.width.clamp(0.0, double.infinity);
    final full = bounds.height.clamp(0.0, double.infinity);
    BoxConstraints upTo(double h) =>
        BoxConstraints(minWidth: width, maxWidth: width, maxHeight: h);

    child.layout(upTo(full), parentUsesSize: true);
    final natural = child.size.height;
    final roomBelow = bounds.bottom - (_target.bottom + gap);
    final roomAbove = (_target.top - gap) - bounds.top;
    final preferBelow = _target.center.dy < size.height * .55;
    final preferred = preferBelow ? roomBelow : roomAbove;
    final other = preferBelow ? roomAbove : roomBelow;

    final bool below;
    if (natural <= preferred) {
      below = preferBelow;
    } else if (natural <= other) {
      below = !preferBelow;
    } else {
      below = roomBelow >= roomAbove;
      final room = below ? roomBelow : roomAbove;
      final cap = room >= minCard ? room : minCard;
      if (cap < natural) child.layout(upTo(cap), parentUsesSize: true);
    }

    final h = child.size.height;
    var top = below ? _window.bottom + gap : _window.top - gap - h;
    final maxTop = bounds.bottom - h;
    top = maxTop < bounds.top ? bounds.top : top.clamp(bounds.top, maxTop);
    (child.parentData! as BoxParentData).offset = Offset(bounds.left, top);
  }
}

class _ScrimPainter extends CustomPainter {
  _ScrimPainter({
    required this.rect,
    required this.scrim,
    required this.ring,
    required this.spread,
  });
  final Rect rect;
  final Color scrim;
  final Color ring;
  final double spread;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rect.isEmpty
        ? null
        : RRect.fromRectAndRadius(
            rect,
            Radius.circular(
              rect.shortestSide < 40 ? rect.shortestSide / 2 : 18,
            ),
          );
    final path = Path()..addRect(Offset.zero & size);
    if (r != null) path.addRRect(r);
    canvas.drawPath(
      path..fillType = PathFillType.evenOdd,
      Paint()..color = scrim,
    );
    if (r != null) {
      canvas.drawRRect(
        r.inflate(spread),
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_ScrimPainter o) =>
      o.rect != rect ||
      o.scrim != scrim ||
      o.ring != ring ||
      o.spread != spread;
}
