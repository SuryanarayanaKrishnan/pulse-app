import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/entitlement/entitlement.dart';
import '../../core/router/route_match.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session.dart';
import '../discover/all_features_sheet.dart' show showAllFeaturesSheet;
import '../discover/feature_catalog.dart' show tabRoutes;
import '../discover/feature_news.dart' show featureNewsProvider;
import '../discover/whats_new.dart';
import 'intro/areas/home.dart' show homeCardScreen;
import 'intro/intro_scheduler.dart';
import 'intro/intro_signals.dart';
import 'nudge_catalog.dart';
import 'tour_progress.dart';

export 'nudge_catalog.dart';

/// The Home cards as the scheduler has them, keyed by card id (not intro
/// id), for Settings and tests. Always in step: it is read from the
/// scheduler's state.
@immutable
class NudgeStore {
  const NudgeStore({
    this.loaded = false,
    this.records = const {},
    this.opened = const {},
    this.lastMs,
    this.lastSpotlightMs,
  });

  factory NudgeStore.of(IntroState s) {
    final records = <String, IntroRecord>{};
    final opened = <String, int>{};
    for (final n in nudges) {
      final r = s.records[nudgeIntroId(n.id)];
      if (r == null) continue;
      records[n.id] = r;
      if (r.openedMs != null) opened[n.id] = r.openedMs!;
    }
    return NudgeStore(
      loaded: s.loaded,
      records: records,
      opened: opened,
      lastMs: s.budget.lastShownMs,
      lastSpotlightMs: s.budget.spotMs,
    );
  }

  final bool loaded;
  final Map<String, IntroRecord> records;

  /// When each card's feature was last opened (ms), by any route.
  final Map<String, int> opened;

  /// The last intro counted against the day (any intro, not only cards).
  final int? lastMs;
  final int? lastSpotlightMs;

  /// Cards shown at least once.
  Set<String> get seen => {
    for (final e in records.entries)
      if (e.value.seen) e.key,
  };
}

/// Which Home card shows, asked of the intro scheduler (#663): one intro a
/// day and one a session across every kind of intro (so no card on a day a
/// walkthrough ran), contextual cards first, then "What's new" once after
/// an update (#670, `discover/whats_new.dart`), two re-intros 21 days
/// apart, and never in the demo, on sample data, before setup or before
/// the opening tour. A card whose feature is used ([introSignalsProvider])
/// stops for good.
///
/// The card chosen this session stays on Home until it is answered or the
/// session ends. While Home is covered it lets the slot go, and takes it
/// back ([IntroController.resume]) when Home is in front again.
class NudgeController extends Notifier<NudgeStore> {
  /// The keys older builds kept for each card. The scheduler reads them on
  /// an upgrade and keeps them written for one release (`IntroLegacy`).
  static const seenPrefix = 'nudge.seen.';
  static const recPrefix = 'nudge.rec.';
  static const openedPrefix = 'nudge.opened.';
  static const lastKey = 'nudge.last';
  static const spotlightKey = 'nudge.spotlight';

  /// The card chosen this session, and whether it was on screen.
  NudgePick? _chosen;
  int? _chosenSession;
  bool _shown = false;

  @override
  NudgeStore build() => NudgeStore.of(ref.watch(introProvider));

  IntroController get _intros => ref.read(introProvider.notifier);

  /// The intro id of the card [id]: `card_<id>`, or `whats_new` for the
  /// "What's new" card (whose card id is its intro id).
  static String _iid(String id) =>
      id == whatsNewIntroId ? whatsNewIntroId : nudgeIntroId(id);

  static const _request = IntroRequest(
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
  );

  /// Cards wait for the opening tour, and never show over sample money.
  /// They also wait until Search's "New" marks are read, so the first open
  /// after an update gives its slot to "What's new", not a queue card.
  bool get _allowed {
    if (!ref.read(tourProgressProvider).tourSeen) return false;
    if (!ref.read(featureNewsProvider).loaded) return false;
    return !ref.read(sessionProvider).demo;
  }

  NudgePick? _toPick(IntroPick? p) {
    if (p == null) return null;
    if (p.id == whatsNewIntroId) {
      final m = p.moment;
      if (m == null) return null;
      return NudgePick(
        Nudge(
          id: whatsNewIntroId,
          icon: whatsNewIcon,
          title: m.title ?? 'New in this update',
          body: m.body ?? '',
          route: homeCardScreen,
        ),
        NudgeKind.whatsNew,
        NudgeMoment(m.key, title: m.title, body: m.body),
      );
    }
    final id = nudgeIdOfIntro(p.id);
    final n = id == null ? null : nudgeById(id);
    if (n == null) return null;
    final kind = switch (p.kind) {
      IntroKind.contextual => NudgeKind.contextual,
      IntroKind.spotlight => NudgeKind.spotlight,
      _ => NudgeKind.queue,
    };
    final m = p.moment;
    return NudgePick(
      n,
      kind,
      m == null ? null : NudgeMoment(m.key, title: m.title, body: m.body),
    );
  }

  /// The card chosen this session, while it still may show: not answered,
  /// not used, same session, and (until shown) still holding its grant.
  NudgePick? get chosen {
    final c = _chosen;
    if (c == null) return null;
    final id = _iid(c.id);
    final i = _intros;
    final rec = i.record(id);
    // A per-moment card (the cap card, "What's new") tapped in an earlier
    // moment is still wanted in this one: only its use ends it.
    final perMoment = c.moment != null && rec.tapped && !rec.used;
    final stale =
        i.session.index != _chosenSession ||
        (rec.finished && !perMoment) ||
        ref.read(introSignalsProvider).used.contains(id) ||
        (!_shown && i.lock.introId != id);
    if (stale) {
      _chosen = null;
      return null;
    }
    return c;
  }

  /// What [current] would return, without choosing it. Home's Today slot
  /// uses it to let a contextual card take the place of the cap card.
  NudgePick? peek() {
    if (!_allowed) return null;
    return chosen ?? _toPick(_intros.peek(_request).pick);
  }

  /// The card to show now, or null. A new one reserves the Home slot; call
  /// [shown] once it is on screen. Nothing new while Home is [covered].
  NudgePick? current({bool covered = false}) {
    if (!_allowed) return null;
    final c = chosen;
    if (c != null || covered) return c;
    final granted = _intros.requestSlot(_request);
    final p = _toPick(granted);
    // A grant this card cannot draw is given back at once, not held for
    // the reservation timeout.
    if (granted != null && p == null) _intros.release(granted.id);
    if (p != null) {
      _chosen = p;
      _chosenSession = _intros.session.index;
      _shown = false;
    }
    return p;
  }

  /// The card [id] is on screen: counted once.
  void shown(String id) {
    final c = _chosen;
    if (c == null || c.id != id || _shown) return;
    _shown = true;
    _intros.markShown(_iid(id));
  }

  /// Whether the card [id] holds the Home slot now.
  bool holds(String id) => _intros.lock.introId == _iid(id);

  /// Home is in front again: the card shown earlier takes the slot back.
  /// False when another intro is up or a never-rule holds.
  bool hold(String id) => _shown && _intros.resume(_iid(id));

  /// The card left the screen unanswered (Home covered, the card replaced):
  /// the slot is free for other intros. A card never shown is forgotten.
  void letGo(String id) {
    _intros.release(_iid(id));
    if (!_shown && _chosen?.id == id) _chosen = null;
  }

  /// The card was tapped: it never comes back.
  Future<void> tapped(String id) async {
    if (_chosen?.id == id) _chosen = null;
    _intros.markTapped(_iid(id));
  }

  /// The card was closed with its X: it may come back, much later.
  Future<void> dismissed(String id) async {
    if (_chosen?.id == id) _chosen = null;
    _intros.markDismissed(_iid(id));
  }

  /// A screen opened ([location]: its path and query): when it is a card's
  /// feature, that card waits before coming back to introduce what the
  /// person already found. A view (`?view=`, `?pane=`) only counts for the
  /// card that names it ([routeOpens]).
  Future<void> noteOpened(String location) async {
    for (final n in nudges) {
      if (routeOpens(n.route, location)) {
        _intros.markOpened(nudgeIntroId(n.id));
      }
    }
  }

  /// Settings > Reset tips: cards may show again, except those tapped or
  /// whose feature is used.
  Future<void> resetAll() async {
    _chosen = null;
    await _intros.resetSeen(ids: [for (final n in nudges) nudgeIntroId(n.id)]);
  }
}

final nudgeProvider = NotifierProvider<NudgeController, NudgeStore>(
  NudgeController.new,
);

/// The one quiet "worth knowing" card on Home. The whole card opens the
/// feature; the X puts it away. Nothing when no card is due.
class NudgeCard extends ConsumerStatefulWidget {
  const NudgeCard({super.key});
  @override
  ConsumerState<NudgeCard> createState() => _NudgeCardState();
}

class _NudgeCardState extends ConsumerState<NudgeCard> {
  bool _hidden = false;

  /// The card this widget put on screen, and its controller, for [dispose]
  /// (where `ref` may no longer be read).
  String? _onScreen;
  NudgeController? _ctl;

  void _afterFrame(VoidCallback f) =>
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) f();
      });

  @override
  void dispose() {
    final id = _onScreen;
    if (id != null) {
      try {
        _ctl?.letGo(id);
      } on Object {
        // The app is closing: nothing holds the slot anyway.
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(nudgeProvider);
    ref.watch(tourProgressProvider);
    // Relevance and moments: a card waits for the facts it depends on.
    ref.watch(introSignalsProvider);
    // Home cards wait for Search's New marks ("What's new", #670).
    ref.watch(featureNewsProvider);
    final plus = ref.watch(canUseProvider(PlusFeature.assistant));
    if (_hidden) return const SizedBox.shrink();
    final ctl = ref.read(nudgeProvider.notifier);
    _ctl = ctl;
    // Another tab, or a screen over Home: nobody sees the card, so the slot
    // is free for whatever is in front.
    final covered = introCovered(context);
    final n = ctl.current(covered: covered);
    if (n == null) {
      _onScreen = null;
      return const SizedBox.shrink();
    }
    if (covered) {
      if (ctl.holds(n.id)) _afterFrame(() => ctl.letGo(n.id));
      _onScreen = null;
      return const SizedBox.shrink();
    }
    // Shown earlier this session, then covered: take the slot back first.
    if (!ctl.holds(n.id) && !ctl.hold(n.id)) {
      _onScreen = null;
      return const SizedBox.shrink();
    }
    _onScreen = n.id;
    _afterFrame(() => ctl.shown(n.id));

    final c = context.pc;
    final needsPlus = n.nudge.needsPlus && !plus;
    final kindLabel = switch (n.kind) {
      NudgeKind.spotlight => 'Did you know',
      NudgeKind.contextual => 'Right now',
      // Its title says it: "New in this update: ...".
      NudgeKind.whatsNew || NudgeKind.queue => null,
    };
    // Said before it is tapped: nobody is sold a feature they cannot open.
    final plusNote = needsPlus ? 'Part of Pulse Pro' : null;
    final label = kindLabel ?? plusNote;
    final body = kindLabel != null && plusNote != null
        ? '${n.body} $plusNote.'
        : n.body;
    final route = needsPlus ? Routes.plus : n.nudge.route;

    void open() {
      ctl.tapped(n.id);
      _onScreen = null;
      setState(() => _hidden = true);
      if (n.kind == NudgeKind.whatsNew) {
        // Search, showing only what the update added.
        showAllFeaturesSheet(context, onlyNew: true);
        return;
      }
      // A tab is switched to, not stacked on top of itself.
      if (tabRoutes.contains(Uri.parse(route).path)) {
        context.go(route);
      } else {
        context.push(route);
      }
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
                        body,
                        key: const Key('nudge_body'),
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
                    ctl.dismissed(n.id);
                    _onScreen = null;
                    setState(() => _hidden = true);
                  },
                  child: SizedBox(
                    width: 48,
                    height: 48,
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
