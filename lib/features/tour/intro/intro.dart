/// What an intro is, what a surface asks for, and what the scheduler answers.
///
/// Pure Dart (no Flutter), so the rules in `intro_picker.dart` are tested
/// with plain values and an injected clock. See `intro_scheduler.dart` for
/// the API surfaces call, and `docs/INTROS.md` for the overview.
library;

/// Where an intro shows. Decides the analytics `surface` value and, for
/// [walkthrough], that the intro is blocking.
enum IntroSurface {
  /// A first-visit walkthrough that dims the screen (blocking).
  walkthrough('walkthrough'),

  /// The one quiet "worth knowing" card on Home.
  homeCard('home_card'),

  /// A card inside another screen (the Wealth intro, for example).
  screenCard('screen_card'),

  /// A slim first-visit tab tip above the tab bar.
  tip('tip'),

  /// The quick-button coach bubble.
  quickTip('quick_tip');

  const IntroSurface(this.key);

  /// The analytics value (snake case, fixed).
  final String key;
}

/// Why an intro was picked, in priority order (first wins).
enum IntroKind {
  /// The data says the feature is useful right now (a cap nearly used).
  contextual('contextual'),

  /// The person opened the intro's screen for the first time.
  firstVisit('first_visit'),

  /// Something an update added.
  whatsNew('whats_new'),

  /// The next intro not shown yet.
  queue('queue'),

  /// Shown before, still unused, and due again.
  reintro('reintro'),

  /// An occasional "Did you know", at most every [introSpotlightEvery].
  spotlight('spotlight'),

  /// The person asked for it (Settings, "Show me around"). Bypasses every
  /// budget and record rule; only waits for another intro to close.
  prompted('prompted');

  const IntroKind(this.key);

  /// The analytics value (snake case, fixed).
  final String key;
}

/// Default wait before an unused intro may come back.
const introReintroAfter = Duration(days: 21);

/// Default number of times an intro may come back after its first showing.
const introMaxReintros = 2;

/// A "Did you know" spotlight shows at most once in this long.
const introSpotlightEvery = Duration(days: 5);

/// Unprompted, budgeted intros per app session.
const introsPerSession = 1;

/// Blocking walkthroughs per app session.
const blockingIntrosPerSession = 1;

/// Unprompted, budgeted intros per day. The first-visit intro for the screen
/// in front may use one more slot ([introFirstVisitExtraPerDay]) that day.
const introsPerDay = 1;

/// The extra daily slot only a first-visit intro may use.
const introFirstVisitExtraPerDay = 1;

/// After this many dismissals in a row an intro stops for good.
const introStopAfterDismissals = 2;

/// An app session: a cold start, or coming back after this long away.
const introSessionGap = Duration(minutes: 30);

/// A slot granted with `requestSlot` but not shown within this long is
/// given back, so a surface that went away cannot hold the lock forever.
const introReservationTimeout = Duration(seconds: 30);

/// What makes a contextual (or per-moment) intro fire now. [key] names the
/// moment (a card and its cap cycle, an app build), so a per-moment intro
/// shows once for each.
class IntroMoment {
  const IntroMoment(this.key, {this.title, this.body});
  final String key;

  /// Optional words for this moment, for the surface to show.
  final String? title;
  final String? body;

  @override
  bool operator ==(Object other) =>
      other is IntroMoment &&
      other.key == key &&
      other.title == title &&
      other.body == body;

  @override
  int get hashCode => Object.hash(key, title, body);
}

/// One feature introduction. Pure data: what it is, where it shows and how
/// often it may. The words and the drawing belong to its surface.
class Intro {
  const Intro({
    required this.id,
    required this.surface,
    this.screen,
    this.label,
    this.firstVisit = false,
    this.whatsNew = false,
    this.spotlight = false,
    this.contextOnly = false,
    this.perMoment = false,
    this.light = false,
    this.maxReintros = introMaxReintros,
    this.reintroAfter = introReintroAfter,
  }) : assert(
         !firstVisit || screen != null,
         'A first-visit intro names its screen',
       );

  /// Stable id: `intro.rec.<id>` in storage and the analytics `intro` value.
  /// Snake case, under 24 characters, listed in `AnalyticsSchema.introIds`.
  final String id;

  final IntroSurface surface;

  /// The route path this intro lives on (`/budget`). An intro with a screen
  /// is only a candidate when the request names the same screen.
  final String? screen;

  /// A short name for Settings > Tips and walkthroughs.
  final String? label;

  /// Introduces [screen] on its first visit.
  final bool firstVisit;

  /// Introduces what an update added.
  final bool whatsNew;

  /// Only shown as a "Did you know" spotlight.
  final bool spotlight;

  /// Only shown when its moment fires, never from the queue.
  final bool contextOnly;

  /// Shown once per moment (no lifetime cap); stops after
  /// [introStopAfterDismissals] dismissals in a row.
  final bool perMoment;

  /// A light intro (tab tips, the quick-button bubble) does not use the
  /// session or day budget. It still never shows in the demo, before setup,
  /// over a sheet or walkthrough, or once used.
  final bool light;

  /// How many times it may come back after its first showing.
  final int maxReintros;

  /// How long after its last showing it may come back.
  final Duration reintroAfter;

  /// A walkthrough dims the screen and takes the blocking slot.
  bool get blocking => surface == IntroSurface.walkthrough;
}

/// Facts about each intro's feature, read from the app's own data (#662
/// fills these in). Keyed by intro id. Missing means "not known": the intro
/// counts as relevant, unused and without a moment.
class IntroSignals {
  const IntroSignals({
    this.used = const {},
    this.relevant = const {},
    this.moments = const {},
  });

  static const none = IntroSignals();

  /// Intros whose feature the person already uses. They stop for good.
  final Set<String> used;

  /// False where the feature does not apply now (no cards, already has a
  /// goal). Missing means relevant.
  final Map<String, bool> relevant;

  /// Moments firing now: a contextual intro jumps the queue, a per-moment
  /// intro shows once per moment key.
  final Map<String, IntroMoment> moments;

  bool isRelevant(String id) => relevant[id] ?? true;
}

/// What a surface asks the scheduler for.
class IntroRequest {
  const IntroRequest({
    this.surface,
    this.screen,
    this.ids,
    this.prompted = false,
    this.covered = false,
  }) : _id = null;

  /// May one specific intro show now (a walkthrough on its screen)?
  const IntroRequest.forIntro(String id, {this.screen, this.covered = false})
    : surface = null,
      ids = const [],
      prompted = false,
      _id = id;

  /// The person asked for this intro (Settings, "Show me around").
  const IntroRequest.replay(String id, {this.screen})
    : surface = null,
      ids = const [],
      prompted = true,
      covered = false,
      _id = id;

  /// Only intros on this surface (null: any).
  final IntroSurface? surface;

  /// The route path in front (`/home`). First-visit intros need it, and
  /// screen-bound intros only match their own screen.
  final String? screen;

  /// Only these intros, in this order of preference (null: any).
  final List<String>? ids;

  /// The person asked for it: no budget or record rule applies.
  final bool prompted;

  /// The asking surface is not the screen in front (a sheet or another
  /// route covers it, or its tab is offstage). See `introCovered`.
  final bool covered;

  final String? _id;

  /// The ids this request is limited to, or null for any.
  List<String>? get onlyIds => _id != null ? [_id] : ids;
}

/// Why nothing (or something) was granted. The first rule that refused,
/// for tests and debugging.
enum IntroOutcome {
  granted,

  /// Stored records are still being read.
  loading,

  /// Storage could not be read: stay quiet rather than replay.
  storageFailed,

  /// Remote flag `intros_off` is on.
  remoteOff,

  /// The demo household is showing.
  demo,

  /// The app runs on sample data (a preview or a demo build).
  sampleData,

  /// The person has not finished setting up.
  notSetUp,

  /// Another intro holds the slot (reserved or on screen).
  introUp,

  /// A walkthrough is open.
  walkthroughOpen,

  /// A sheet, dialog or menu is open.
  sheetOpen,

  /// The keyboard is up.
  keyboardOpen,

  /// An important prompt holds the screen (`holdPrompt`).
  promptOpen,

  /// The asking surface is not in front.
  covered,

  /// This session already had its intro.
  sessionUsed,

  /// This session already had its blocking walkthrough.
  blockingUsed,

  /// Today's slots are used.
  dayUsed,

  /// No intro is due for this request.
  nothingDue,
}

/// What may not be shown over, read at the moment of asking.
class IntroBlockers {
  const IntroBlockers({
    this.storageFailed = false,
    this.introsOff = false,
    this.demo = false,
    this.sampleData = false,
    this.notSetUp = false,
    this.introUp = false,
    this.walkthroughOpen = false,
    this.sheetOpen = false,
    this.keyboardOpen = false,
    this.promptOpen = false,
  });

  static const none = IntroBlockers();

  final bool storageFailed;
  final bool introsOff;
  final bool demo;
  final bool sampleData;
  final bool notSetUp;
  final bool introUp;
  final bool walkthroughOpen;
  final bool sheetOpen;
  final bool keyboardOpen;
  final bool promptOpen;
}

/// The intro granted, why, and for which moment.
class IntroPick {
  const IntroPick(this.intro, this.kind, [this.moment]);
  final Intro intro;
  final IntroKind kind;
  final IntroMoment? moment;

  String get id => intro.id;
  bool get blocking => intro.blocking;
}

class IntroDecision {
  const IntroDecision.granted(IntroPick this.pick)
    : outcome = IntroOutcome.granted;
  const IntroDecision.refused(this.outcome) : pick = null;

  final IntroPick? pick;
  final IntroOutcome outcome;

  bool get granted => pick != null;
}
