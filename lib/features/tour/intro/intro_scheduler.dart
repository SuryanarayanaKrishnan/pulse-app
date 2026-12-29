/// The one intro scheduler: at most one feature intro at a time, a small
/// budget per session and per day, unused features re-introduced, and
/// every intro measured (with consent).
///
/// ## Using it from a surface
///
/// ```dart
/// final intros = ref.read(introProvider.notifier);
///
/// // 1. Ask. A grant reserves the slot and takes the prompt lock.
/// final pick = intros.requestSlot(IntroRequest(
///   surface: IntroSurface.homeCard,
///   screen: '/home',
///   covered: introCovered(context),
/// ));
/// if (pick == null) return; // nothing now; ask again on a later visit
///
/// // 2. Once it is really on screen (a tip after 3 s, a card at once):
/// intros.markShown(pick.id);
///
/// // 3. Then exactly one of:
/// intros.markTapped(pick.id);    // opened the feature: never again
/// intros.markDismissed(pick.id); // closed it: may return (re-intro)
/// intros.release(pick.id);       // went away unanswered (dispose)
/// ```
///
/// A grant not marked shown within [introReservationTimeout] is given back
/// by itself, and [release] before [markShown] costs nothing. Call
/// [IntroController.release] from `dispose` whatever happened.
///
/// | call | what it does |
/// |------|--------------|
/// | `requestSlot(IntroRequest)` | the intro to show now, or null; reserves it |
/// | `decide(IntroRequest)` | the same, with the [IntroOutcome] that refused |
/// | `peek(IntroRequest)` | what `decide` would answer, reserving nothing |
/// | `isBlockingSlotAvailable(screen:)` | may a walkthrough start on this screen now |
/// | `markShown(id)` | on screen: counts the budget, records it, `intro_shown` |
/// | `markTapped(id)` | tapped: stops for good, `intro_tapped` |
/// | `markDismissed(id)` | closed: may come back, `intro_dismissed` |
/// | `markUsed(id)` | the feature is in use: stops for good, `intro_used` |
/// | `markOpened(id)` | its screen opened: a re-intro waits |
/// | `markCovered(id)` | another intro said the same: counts as seen, quietly |
/// | `release(id)` | gives the slot back (nothing counted if not shown) |
/// | `resume(id)` | an intro shown this session is in front again: takes the slot back, counting nothing |
/// | `holdPrompt(reason)` | an important prompt is up: no intro until `release()` |
/// | `promptLock` | `ValueListenable<IntroLock>`: is an intro, walkthrough or prompt up |
/// | `resetSeen(ids:)` | Settings > Reset: forget showings, keep tapped and used |
/// | `IntroRequest.replay(id)` | the person asked: skips every budget |
///
/// `ref.watch(introProvider)` gives an [IntroState] snapshot (records,
/// budget, session, lock), updated right after each change.
///
/// ## Rules
///
/// See `intro_picker.dart`. Sessions are tracked here from the app
/// lifecycle: a cold start, or coming back after [introSessionGap] away.
///
/// ## Storage
///
/// `intro.rec.<id>` per intro (`intro_record.dart`), `intro.budget` for the
/// day (`intro_budget.dart`), in the same settings store as the tour. Old
/// keys are read so an upgrade replays nothing, and kept written for one
/// release (`intro_legacy.dart`). This scheduler only writes old keys when
/// a mark call is made for that intro; it never changes the in-memory state
/// of `TourProgressController`, `CoachProgressController`,
/// `NudgeController` or `quickButtonState`, so a surface moved onto it
/// keeps those in step (or retires them) in its own ticket.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../capture/kv_store.dart';
import '../../../core/analytics/analytics.dart';
import '../../../core/demo/demo_gate.dart';
import '../../../core/env/env.dart';
import '../../../core/router/modal_tracker.dart';
import '../../../core/utils/app_clock.dart';
import '../../../data/providers.dart'
    show featureFlagProvider, localDatabaseProvider;
import '../../auth/session.dart';
import '../../coach/coach.dart' show coachOpen;
import '../tour_progress.dart' show tourKvProvider;
import 'intro.dart';
import 'intro_budget.dart';
import 'intro_legacy.dart';
import 'intro_picker.dart';
import 'intro_record.dart';
import 'intro_registry.dart';
import 'intro_signals.dart';

export 'intro.dart';
export 'intro_budget.dart' show IntroBudget, IntroSession;
export 'intro_record.dart' show IntroRecord;

/// Remote flag that turns every unprompted intro off.
const introsOffFlag = 'intros_off';

/// Everything the scheduler reads from the rest of the app, in one place so
/// tests hand in their own.
abstract class IntroEnvironment {
  DateTime now();

  /// The demo household is showing.
  bool get demo;

  /// The app runs on sample data (a demo build, or a preview with no
  /// ledger).
  bool get sampleData;

  /// The person finished setting up (onboarded on their own ledger).
  bool get setUp;

  /// Remote flag [introsOffFlag].
  bool get introsOff;

  /// A walkthrough is on screen.
  bool get walkthroughOpen;

  /// A sheet, dialog or menu is open on the root navigator.
  bool get sheetOpen;

  /// The on-screen keyboard is up.
  bool get keyboardOpen;

  /// Calls [onChange] for each app lifecycle change. Returns a function
  /// that stops listening.
  VoidCallback listenLifecycle(void Function(AppLifecycleState) onChange);
}

/// The real app.
class LiveIntroEnvironment implements IntroEnvironment {
  LiveIntroEnvironment(this.ref);
  final Ref ref;

  @override
  DateTime now() => AppClock.now();

  @override
  bool get demo => ref.read(sessionProvider).demo || DemoGate.active;

  @override
  bool get sampleData =>
      Env.demoData || ref.read(localDatabaseProvider) == null;

  @override
  bool get setUp {
    final s = ref.read(sessionProvider);
    return s.onboarded && !s.mustSignIn;
  }

  @override
  bool get introsOff => ref.read(featureFlagProvider(introsOffFlag));

  @override
  bool get walkthroughOpen => coachOpen.value > 0;

  @override
  bool get sheetOpen => ModalTracker.openNow > 0;

  @override
  bool get keyboardOpen {
    try {
      return WidgetsBinding.instance.platformDispatcher.views.any(
        (v) => v.viewInsets.bottom > 0,
      );
    } on Object {
      return false;
    }
  }

  @override
  VoidCallback listenLifecycle(void Function(AppLifecycleState) onChange) {
    try {
      final l = AppLifecycleListener(onStateChange: onChange);
      return l.dispose;
    } on Object {
      // No binding (plain unit tests): no lifecycle, one long session.
      return () {};
    }
  }
}

final introEnvironmentProvider = Provider<IntroEnvironment>(
  LiveIntroEnvironment.new,
);

/// Where records live: the tour's settings store.
final introKvProvider = Provider<KvStore>((ref) => ref.watch(tourKvProvider));

/// Raw `shared_preferences` booleans, for `quick_button_coach_seen`.
final introLegacyPrefsProvider = Provider<LegacyPrefs>(
  (ref) => const SharedPrefsLegacyPrefs(),
);

/// Every registered intro. Tests hand in their own.
final introRegistryProvider = Provider<List<Intro>>((ref) => introRegistry);

/// Whether an intro, a walkthrough or an important prompt is up. Other code
/// checks it before opening a sheet by itself.
@immutable
class IntroLock {
  const IntroLock({
    this.introId,
    this.kind,
    this.moment,
    this.blocking = false,
    this.shown = false,
    this.reservedMs,
    this.holds = 0,
  });

  static const none = IntroLock();

  /// The intro holding the slot (reserved or on screen), or null.
  final String? introId;
  final IntroKind? kind;
  final IntroMoment? moment;

  /// The holder is a walkthrough.
  final bool blocking;

  /// The holder was marked shown (not just reserved).
  final bool shown;
  final int? reservedMs;

  /// Important prompts holding the screen ([IntroController.holdPrompt]).
  final int holds;

  bool get introUp => introId != null;
  bool get walkthroughUp => introUp && blocking;
  bool get promptHeld => holds > 0;

  /// Anything up: do not open another sheet or intro over it.
  bool get any => introUp || promptHeld;

  IntroLock withHolds(int n) => IntroLock(
    introId: introId,
    kind: kind,
    moment: moment,
    blocking: blocking,
    shown: shown,
    reservedMs: reservedMs,
    holds: n,
  );

  IntroLock asShown() => IntroLock(
    introId: introId,
    kind: kind,
    moment: moment,
    blocking: blocking,
    shown: true,
    reservedMs: reservedMs,
    holds: holds,
  );

  IntroLock cleared() => IntroLock(holds: holds);

  @override
  bool operator ==(Object other) =>
      other is IntroLock &&
      other.introId == introId &&
      other.kind == kind &&
      other.moment == moment &&
      other.blocking == blocking &&
      other.shown == shown &&
      other.reservedMs == reservedMs &&
      other.holds == holds;

  @override
  int get hashCode =>
      Object.hash(introId, kind, moment, blocking, shown, reservedMs, holds);
}

@immutable
class IntroState {
  const IntroState({
    this.loaded = false,
    this.storageFailed = false,
    this.records = const {},
    this.budget = IntroBudget.empty,
    this.session = const IntroSession(),
    this.lock = IntroLock.none,
  });
  final bool loaded;

  /// Storage could not be read: every unprompted intro stays quiet.
  final bool storageFailed;
  final Map<String, IntroRecord> records;
  final IntroBudget budget;
  final IntroSession session;
  final IntroLock lock;

  IntroRecord record(String id) => records[id] ?? IntroRecord.empty;
}

/// An important prompt holding the screen. [release] is safe to call twice.
class IntroPromptHold {
  IntroPromptHold._(this._owner, this.reason);
  final IntroController _owner;
  final String reason;
  bool _released = false;
  bool get released => _released;

  void release() {
    if (_released) return;
    _released = true;
    _owner._dropHold(this);
  }
}

class IntroController extends Notifier<IntroState> {
  static const recPrefix = 'intro.rec.';
  static const budgetKey = 'intro.budget';

  // The live values. [state] is a snapshot published right after each
  // change (never during a build), so surfaces may ask from `build`.
  var _loaded = false;
  var _storageFailed = false;
  var _records = <String, IntroRecord>{};
  var _budget = IntroBudget.empty;
  var _session = const IntroSession();
  var _lock = IntroLock.none;
  final _holds = <IntroPromptHold>{};
  final _kinds = <String, IntroKind>{};
  int? _awayMs;
  bool _publishQueued = false;

  /// Writes run one after another, in the order the answers came, so a
  /// slower write can never put back an older record.
  Future<void> _writes = Future.value();

  late ValueNotifier<IntroLock> _lockListenable;

  late Future<void> _ready;

  /// Completes once the stored records have been read.
  Future<void> get ready => _ready;

  /// Whether an intro, a walkthrough or an important prompt is up, for code
  /// outside Riverpod. Updated right after each change.
  ValueListenable<IntroLock> get promptLock => _lockListenable;

  /// The live lock (no wait for the next publish).
  IntroLock get lock => _lock;

  /// The live record for [id].
  IntroRecord record(String id) => _records[id] ?? IntroRecord.empty;

  IntroBudget get budget => _budget;
  IntroSession get session => _session;
  bool get loaded => _loaded;
  bool get storageFailed => _storageFailed;

  IntroEnvironment get _env => ref.read(introEnvironmentProvider);
  KvStore get _kv => ref.read(introKvProvider);
  LegacyPrefs get _prefs => ref.read(introLegacyPrefsProvider);
  List<Intro> get _intros => ref.read(introRegistryProvider);

  @override
  IntroState build() {
    final env = ref.read(introEnvironmentProvider);
    _lockListenable = ValueNotifier<IntroLock>(_lock);
    _session = IntroSession(startedMs: env.now().millisecondsSinceEpoch);
    final stop = env.listenLifecycle(noteLifecycle);
    ref.onDispose(() {
      stop();
      _lockListenable.dispose();
    });
    _ready = _load();
    return IntroState(session: _session);
  }

  // ---- Loading and migration ----

  Future<void> _load() async {
    try {
      final kv = _kv;
      final prefs = _prefs;
      final now = _env.now();
      final nowMs = now.millisecondsSinceEpoch;
      final ids = {for (final i in _intros) i.id, ...IntroLegacy.ids};
      final recs = <String, IntroRecord>{};
      final raws = <String, String?>{};
      final writes = <String, String>{};
      for (final id in ids) {
        final raw = raws[id] = await kv.read('$recPrefix$id');
        final stored = IntroRecord.decode(raw);
        final legacy = await IntroLegacy.read(id, kv, prefs);
        var rec = (stored ?? IntroRecord.empty).merge(legacy);
        // Seen under an old key with no time: count it as shown now, so a
        // re-intro waits its full gap from the upgrade instead of firing.
        if (rec.seen &&
            rec.lastShownMs == null &&
            (rec.dismissedMs ?? 0) == 0) {
          rec = rec.copyWith(lastShownMs: nowMs);
        }
        if (rec == IntroRecord.empty) continue;
        recs[id] = rec;
      }
      final rawBudget = await kv.read(budgetKey);
      final lastNudge = int.tryParse(
        await kv.read(IntroLegacy.nudgeLastKey) ?? '',
      );
      final spotNudge = int.tryParse(
        await kv.read(IntroLegacy.nudgeSpotlightKey) ?? '',
      );
      var budget = IntroBudget.decode(rawBudget);
      if (budget == null) {
        budget = IntroBudget.fromNudge(
          lastMs: lastNudge,
          spotlightMs: spotNudge,
          now: now,
        );
        if (budget != IntroBudget.empty) writes[budgetKey] = budget.encode();
      } else if (spotNudge != null &&
          (budget.spotMs == null || spotNudge > budget.spotMs!)) {
        // The old Home cards still run this release: keep their spotlight.
        budget = IntroBudget(
          day: budget.day,
          count: budget.count,
          lastShownMs: budget.lastShownMs,
          spotMs: spotNudge,
        );
        writes[budgetKey] = budget.encode();
      }
      if (!ref.mounted) return;
      // Marks made while loading are kept, on top of what was read.
      for (final e in _records.entries) {
        recs[e.key] = (recs[e.key] ?? IntroRecord.empty).merge(e.value);
      }
      _records = recs;
      _budget = _budget == IntroBudget.empty ? budget : _budget;
      _loaded = true;
      _publish();
      for (final e in recs.entries) {
        final enc = e.value.encode();
        if (enc != raws[e.key]) writes['$recPrefix${e.key}'] = enc;
      }
      if (writes.isEmpty) return;
      await _queue(() async {
        for (final e in writes.entries) {
          try {
            await kv.write(e.key, e.value);
          } on Object {
            // Read fine, write failed: the migration runs again next start.
          }
        }
      });
    } on Object {
      if (!ref.mounted) return;
      _loaded = true;
      _storageFailed = true;
      _publish();
    }
  }

  // ---- Sessions ----

  /// Follows the app lifecycle: a return after [introSessionGap] away is a
  /// new session. Called by the lifecycle listener; tests call it directly.
  @visibleForTesting
  void noteLifecycle(AppLifecycleState s) {
    final nowMs = _env.now().millisecondsSinceEpoch;
    switch (s) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _awayMs ??= nowMs;
      case AppLifecycleState.resumed:
        final away = _awayMs;
        _awayMs = null;
        if (away != null && nowMs - away >= introSessionGap.inMilliseconds) {
          _newSession(nowMs);
        }
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _newSession(int nowMs) {
    _session = _session.next(nowMs);
    // A card left on screen does not hold the new session's slot; a
    // walkthrough still open does.
    if (_lock.introUp && (!_lock.shown || !_lock.blocking)) {
      _lock = _lock.cleared();
    }
    _publish();
  }

  // ---- Asking ----

  IntroBlockers _blockers() {
    final env = _env;
    return IntroBlockers(
      storageFailed: _storageFailed,
      introsOff: env.introsOff,
      demo: env.demo,
      sampleData: env.sampleData,
      notSetUp: !env.setUp,
      introUp: _lock.introUp,
      walkthroughOpen: env.walkthroughOpen,
      sheetOpen: env.sheetOpen,
      keyboardOpen: env.keyboardOpen,
      promptOpen: _holds.isNotEmpty,
    );
  }

  void _expireReservation(int nowMs) {
    final l = _lock;
    if (l.introUp &&
        !l.shown &&
        nowMs - (l.reservedMs ?? nowMs) >
            introReservationTimeout.inMilliseconds) {
      _lock = l.cleared();
      _publish();
    }
  }

  /// Features found in use (#662's signals) stop for good.
  void _syncUsed(IntroSignals signals) {
    for (final id in signals.used) {
      if (!record(id).used) markUsed(id);
    }
  }

  IntroDecision _pick(IntroRequest r, IntroSignals signals) {
    if (!_loaded) return const IntroDecision.refused(IntroOutcome.loading);
    return pickIntro(
      intros: _intros,
      request: r,
      records: _records,
      budget: _budget,
      session: _session,
      now: _env.now(),
      blockers: _blockers(),
      signals: signals,
    );
  }

  /// What [decide] would answer now, reserving nothing.
  IntroDecision peek(IntroRequest r) {
    _expireReservation(_env.now().millisecondsSinceEpoch);
    return _pick(r, ref.read(introSignalsProvider));
  }

  /// The intro to show now for [r], with the rule that refused when there
  /// is none. A grant reserves the slot: follow it with [markShown] once on
  /// screen, or [release].
  IntroDecision decide(IntroRequest r) {
    // A screen on its way out can still ask after the app's state is gone.
    if (!ref.mounted) return const IntroDecision.refused(IntroOutcome.covered);
    final nowMs = _env.now().millisecondsSinceEpoch;
    _expireReservation(nowMs);
    final signals = ref.read(introSignalsProvider);
    if (_loaded) _syncUsed(signals);
    // The person asked: a card or tip left on screen gives way. A
    // walkthrough still open does not.
    if (r.prompted && _loaded && _lock.introUp && !_lock.blocking) {
      _lock = _lock.cleared();
    }
    final d = _pick(r, signals);
    final p = d.pick;
    if (p != null) {
      _lock = IntroLock(
        introId: p.id,
        kind: p.kind,
        moment: p.moment,
        blocking: p.blocking,
        reservedMs: nowMs,
        holds: _holds.length,
      );
      _kinds[p.id] = p.kind;
      _publish();
    }
    return d;
  }

  /// The intro to show now for [r], or null. See [decide].
  IntroPick? requestSlot(IntroRequest r) => decide(r).pick;

  /// Whether a blocking walkthrough may start now on [screen] (a first
  /// visit there): no intro up, nothing covering, this session's walkthrough
  /// and today's slots not used. Reserves nothing.
  bool isBlockingSlotAvailable({String? screen, bool covered = false}) {
    if (!_loaded) return false;
    _expireReservation(_env.now().millisecondsSinceEpoch);
    final probe = Intro(
      id: '_blocking_probe',
      surface: IntroSurface.walkthrough,
      screen: screen,
      firstVisit: screen != null,
    );
    return pickIntro(
      intros: [probe],
      request: IntroRequest(screen: screen, covered: covered),
      records: const {},
      budget: _budget,
      session: _session,
      now: _env.now(),
      blockers: _blockers(),
    ).granted;
  }

  /// An intro shown earlier this session and not answered is in front
  /// again (Home after another tab, a screen pushed over it closed): it
  /// takes the slot back, counting nothing, when the slot is free and no
  /// never-rule holds. True when it holds the slot now. A surface that let
  /// its slot go when covered ([release]) calls this before it shows the
  /// same intro again, so two intros are never up at once.
  bool resume(String id, {bool covered = false}) {
    if (!_loaded) return false;
    _expireReservation(_env.now().millisecondsSinceEpoch);
    if (_lock.introId == id) return _lock.shown;
    if (_lock.introUp || covered) return false;
    final intro = _intro(id);
    if (intro == null || intro.blocking) return false;
    final rec = record(id);
    final started = _session.startedMs ?? 0;
    if (rec.finished || (rec.lastShownMs ?? -1) < started) return false;
    if (ref.read(introSignalsProvider).used.contains(id)) return false;
    final b = _blockers();
    if (b.storageFailed ||
        b.introsOff ||
        b.demo ||
        b.sampleData ||
        b.notSetUp ||
        b.walkthroughOpen ||
        b.sheetOpen ||
        b.keyboardOpen ||
        b.promptOpen) {
      return false;
    }
    _lock = IntroLock(
      introId: id,
      kind: _kinds[id] ?? IntroKind.queue,
      shown: true,
      reservedMs: _env.now().millisecondsSinceEpoch,
      holds: _holds.length,
    );
    _publish();
    return true;
  }

  // ---- Answers ----

  Intro? _intro(String id) => introById(id, _intros);

  IntroSurface _surface(String id) =>
      _intro(id)?.surface ??
      IntroLegacy.sources[id]?.surface ??
      IntroSurface.screenCard;

  void _track(AnalyticsEvent e) {
    try {
      ref.read(analyticsProvider).track(e);
    } on Object {
      // Analytics never breaks an intro.
    }
  }

  /// The intro is on screen. Counts the session and day budget (unless it
  /// is light or prompted), records the showing and sends `intro_shown`.
  /// [kind] and [moment] are only for an intro shown without [decide]; a
  /// granted intro uses its grant's.
  void markShown(String id, {IntroKind? kind, IntroMoment? moment}) {
    final now = _env.now();
    final nowMs = now.millisecondsSinceEpoch;
    final held = _lock.introId == id;
    if (held && _lock.shown) return;
    final k = held ? _lock.kind ?? IntroKind.queue : kind ?? IntroKind.queue;
    final m = held ? _lock.moment : moment;
    final intro = _intro(id);
    final prompted = k == IntroKind.prompted;
    final light = intro?.light ?? false;
    final blocking =
        intro?.blocking ?? _surface(id) == IntroSurface.walkthrough;
    final before = record(id);
    final rec = prompted
        ? before.replayed(nowMs)
        : before.shown(
            nowMs,
            moment: (intro?.perMoment ?? false) ? m?.key : null,
          );
    final budgeted = !prompted && !light;
    final spotlight = k == IntroKind.spotlight;
    if (budgeted) {
      _budget = _budget.spend(now, spotlight: spotlight);
      _session = _session.spend(blocking: blocking);
    }
    _records = {..._records, id: rec};
    _kinds[id] = k;
    if (held) _lock = _lock.asShown();
    _publish();
    unawaited(
      _persist(
        id,
        rec,
        budget: budgeted,
        shownAtMs: budgeted ? nowMs : null,
        spotlight: spotlight,
      ),
    );
    _track(
      AnalyticsEvent.introShown(
        intro: id,
        kind: k.key,
        surface: _surface(id).key,
      ),
    );
  }

  /// Tapped (opened the feature): it never comes back. Frees the slot.
  void markTapped(String id) {
    final nowMs = _env.now().millisecondsSinceEpoch;
    final rec = record(id).tap(nowMs);
    _answer(id, rec);
    _track(
      AnalyticsEvent.introTapped(
        intro: id,
        kind: (_kinds[id] ?? IntroKind.queue).key,
        surface: _surface(id).key,
      ),
    );
  }

  /// Closed without trying: it may come back as a re-intro (until it was
  /// dismissed [introStopAfterDismissals] times in a row). Frees the slot.
  void markDismissed(String id) {
    final nowMs = _env.now().millisecondsSinceEpoch;
    final rec = record(id).dismiss(nowMs);
    _answer(id, rec);
    _track(
      AnalyticsEvent.introDismissed(
        intro: id,
        kind: (_kinds[id] ?? IntroKind.queue).key,
        surface: _surface(id).key,
      ),
    );
  }

  /// The feature is in use: the intro never comes back. Sends `intro_used`
  /// once, and only for an intro that was shown. Frees the slot if held.
  void markUsed(String id) {
    final before = record(id);
    if (before.used) return;
    final rec = before.use(_env.now().millisecondsSinceEpoch);
    _answer(id, rec);
    if (before.seen) {
      _track(AnalyticsEvent.introUsed(intro: id, surface: _surface(id).key));
    }
  }

  /// The intro's screen opened: a re-intro waits until it was shown again
  /// after this (the person found the feature by themselves).
  void markOpened(String id) {
    final rec = record(id).open(_env.now().millisecondsSinceEpoch);
    _records = {..._records, id: rec};
    _publish();
    unawaited(_persist(id, rec));
  }

  /// Another intro just said what [id] says (a tab's walkthrough covers its
  /// tab tip): [id] counts as seen, so it does not show as new, but it may
  /// still come back as a re-intro. Spends no budget, takes no slot and
  /// sends no analytics (it was not on screen). Writes its old key too.
  /// Does nothing when [id] was already seen.
  void markCovered(String id) {
    final before = record(id);
    if (before.seen) return;
    final rec = before.replayed(_env.now().millisecondsSinceEpoch);
    _records = {..._records, id: rec};
    _publish();
    unawaited(_persist(id, rec));
  }

  void _answer(String id, IntroRecord rec) {
    _records = {..._records, id: rec};
    if (_lock.introId == id) _lock = _lock.cleared();
    _publish();
    unawaited(_persist(id, rec));
  }

  /// Gives the slot back: the intro went away unanswered (its surface was
  /// disposed, the person moved on). Nothing is counted when it was not
  /// marked shown. Safe to call any time.
  void release(String id) {
    if (_lock.introId != id) return;
    _lock = _lock.cleared();
    _publish();
  }

  /// An important prompt (a locked statement, a permission ask) is up: no
  /// intro starts until the hold is released.
  IntroPromptHold holdPrompt(String reason) {
    final h = IntroPromptHold._(this, reason);
    _holds.add(h);
    _lock = _lock.withHolds(_holds.length);
    _publish();
    return h;
  }

  void _dropHold(IntroPromptHold h) {
    if (!_holds.remove(h)) return;
    _lock = _lock.withHolds(_holds.length);
    if (ref.mounted) _publish();
  }

  /// Settings > Reset: every intro in [ids] (default: all but the opening
  /// tour) may show again, except those tapped or whose feature is used.
  /// Its old "seen" keys are cleared too, or the next start would read them
  /// back.
  Future<void> resetSeen({Iterable<String>? ids}) async {
    final all =
        ids ??
        {
          for (final i in _intros) i.id,
          ...IntroLegacy.ids,
        }.where((id) => id != 'tour');
    final changed = <String, IntroRecord>{};
    for (final id in all) {
      changed[id] = record(id).resetSeen();
    }
    _records = {..._records, ...changed};
    _publish();
    final kv = _kv;
    final prefs = _prefs;
    await _queue(() async {
      try {
        for (final e in changed.entries) {
          if (e.value == IntroRecord.empty) {
            await kv.remove('$recPrefix${e.key}');
          } else {
            await kv.write('$recPrefix${e.key}', e.value.encode());
          }
          await IntroLegacy.clearSeen(e.key, e.value, kv, prefs);
        }
      } on Object {
        // Memory is reset; storage catches up on the next mark.
      }
    });
  }

  // ---- Storage ----

  /// Queues the writes for [id]'s new record (and today's budget when a
  /// showing was counted). Everything is read now, so the writes still land
  /// if the scheduler is disposed meanwhile.
  Future<void> _persist(
    String id,
    IntroRecord rec, {
    bool budget = false,
    int? shownAtMs,
    bool spotlight = false,
  }) {
    final KvStore kv;
    final LegacyPrefs prefs;
    try {
      kv = _kv;
      prefs = _prefs;
    } on Object {
      return Future.value();
    }
    final budgetJson = budget ? _budget.encode() : null;
    // Old builds know no "used": a used intro reads as tapped (and seen)
    // there, so they do not show it either.
    final legacy = rec.used
        ? rec.copyWith(tapped: true, shows: rec.shows == 0 ? 1 : null)
        : rec;
    return _queue(() async {
      try {
        await kv.write('$recPrefix$id', rec.encode());
        if (budgetJson != null) await kv.write(budgetKey, budgetJson);
        await IntroLegacy.write(
          id,
          legacy,
          kv,
          prefs,
          shownAtMs: shownAtMs,
          spotlight: spotlight,
        );
      } on Object {
        // Memory keeps the answer; the next answer writes the whole record.
      }
    });
  }

  Future<void> _queue(Future<void> Function() job) =>
      _writes = _writes.then((_) => job());

  void _publish() {
    if (_publishQueued) return;
    _publishQueued = true;
    // After this frame's build: state must not change while widgets build.
    scheduleMicrotask(() {
      _publishQueued = false;
      if (!ref.mounted) return;
      state = IntroState(
        loaded: _loaded,
        storageFailed: _storageFailed,
        records: Map.unmodifiable(_records),
        budget: _budget,
        session: _session,
        lock: _lock,
      );
      _lockListenable.value = _lock;
    });
  }
}

final introProvider = NotifierProvider<IntroController, IntroState>(
  IntroController.new,
);

/// True when the surface at [context] is not the screen in front: its tab
/// is offstage, or a sheet, dialog or another route covers it. Pass it as
/// [IntroRequest.covered].
bool introCovered(BuildContext context) {
  if (!TickerMode.valuesOf(context).enabled) return true;
  final route = ModalRoute.of(context);
  if (route != null && !route.isCurrent) return true;
  final own = Navigator.maybeOf(context);
  final root = Navigator.maybeOf(context, rootNavigator: true);
  // A tab inside the app shell: anything pushed on the root navigator
  // (a sheet, a full-screen page) is on top of it.
  if (own != null && root != null && own != root && root.canPop()) {
    return true;
  }
  return false;
}
