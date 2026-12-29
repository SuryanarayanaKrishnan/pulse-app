/// Which intro (if any) may show now, as one pure function so every rule is
/// tested with plain values and a fixed clock.
///
/// Never, whatever is due:
/// * when storage could not be read, or remote flag `intros_off` is on;
/// * in the demo, on sample data, or before setup is finished;
/// * while another intro holds the slot, a walkthrough, sheet, keyboard or
///   important prompt is open, or the asking surface is not in front.
///
/// Budgets (light intros, see [Intro.light], skip these):
/// * [introsPerSession] intro per session, [blockingIntrosPerSession]
///   blocking walkthrough per session;
/// * [introsPerDay] intro per day; the first-visit intro for the screen in
///   front may use [introFirstVisitExtraPerDay] more that day, but never
///   two in one session.
///
/// Priority, first that is due wins: contextual, first visit, what's new,
/// queue (not shown yet), re-intro, spotlight (every
/// [introSpotlightEvery]). An intro that was tapped or whose feature is
/// used never comes back; one that was dismissed
/// [introStopAfterDismissals] times in a row stops too.
///
/// A prompted request (the person asked) skips all of that and only waits
/// for another intro to close.
library;

import 'intro.dart';
import 'intro_budget.dart';
import 'intro_record.dart';

/// The intros [request] may consider, in registry order (or in the order
/// of [IntroRequest.onlyIds] when it names some).
List<Intro> introCandidates(List<Intro> intros, IntroRequest request) {
  final only = request.onlyIds;
  final pool = only == null
      ? intros
      : [for (final id in only) ...intros.where((i) => i.id == id).take(1)];
  return [
    for (final i in pool)
      if ((request.surface == null || i.surface == request.surface) &&
          // A replay the person asked for may open from anywhere.
          (request.prompted || i.screen == null || i.screen == request.screen))
        i,
  ];
}

/// The never-rules, in the order they are reported.
IntroOutcome? _never(IntroBlockers b, IntroRequest r) {
  if (b.storageFailed) return IntroOutcome.storageFailed;
  if (b.introsOff) return IntroOutcome.remoteOff;
  if (b.demo) return IntroOutcome.demo;
  if (b.sampleData) return IntroOutcome.sampleData;
  if (b.notSetUp) return IntroOutcome.notSetUp;
  if (b.introUp) return IntroOutcome.introUp;
  if (b.walkthroughOpen) return IntroOutcome.walkthroughOpen;
  if (b.sheetOpen) return IntroOutcome.sheetOpen;
  if (b.keyboardOpen) return IntroOutcome.keyboardOpen;
  if (b.promptOpen) return IntroOutcome.promptOpen;
  if (r.covered) return IntroOutcome.covered;
  return null;
}

/// See the library comment for the rules.
IntroDecision pickIntro({
  required List<Intro> intros,
  required IntroRequest request,
  required Map<String, IntroRecord> records,
  required IntroBudget budget,
  required IntroSession session,
  required DateTime now,
  IntroBlockers blockers = IntroBlockers.none,
  IntroSignals signals = IntroSignals.none,
}) {
  final candidates = introCandidates(intros, request);

  if (request.prompted) {
    if (blockers.introUp) return const IntroDecision.refused(.introUp);
    if (candidates.isEmpty) return const IntroDecision.refused(.nothingDue);
    return IntroDecision.granted(IntroPick(candidates.first, .prompted));
  }

  final never = _never(blockers, request);
  if (never != null) return IntroDecision.refused(never);

  final nowMs = now.millisecondsSinceEpoch;
  final today = budget.countOn(now);
  IntroRecord rec(Intro i) => records[i.id] ?? IntroRecord.empty;

  // The first budget rule that held back an intro that was otherwise due,
  // reported when nothing is granted.
  IntroOutcome? heldBy;

  bool fits(Intro i, IntroKind kind) {
    if (i.light) return true;
    IntroOutcome? why;
    if (session.shown >= introsPerSession) {
      why = .sessionUsed;
    } else if (i.blocking &&
        session.blockingShown >= blockingIntrosPerSession) {
      why = .blockingUsed;
    } else if (today >= introsPerDay + introFirstVisitExtraPerDay) {
      why = .dayUsed;
    } else if (today >= introsPerDay &&
        !(kind == .firstVisit && i.screen == request.screen)) {
      why = .dayUsed;
    }
    if (why == null) return true;
    heldBy ??= why;
    return false;
  }

  // Tapped, used or not relevant now: not a candidate at all.
  bool alive(Intro i) {
    final r = rec(i);
    if (r.used || signals.used.contains(i.id)) return false;
    if (!signals.isRelevant(i.id)) return false;
    // A per-moment intro (the cap card) may be tapped in one moment and
    // still be wanted in the next.
    if (r.tapped && !i.perMoment) return false;
    return true;
  }

  bool momentDue(Intro i, IntroMoment m) {
    final r = rec(i);
    return !r.moments.contains(m.key) &&
        r.dismissStreak < introStopAfterDismissals;
  }

  bool freshOrBack(Intro i) {
    final r = rec(i);
    return r.shows == 0 || introCanReturn(i, r, nowMs);
  }

  IntroDecision? grant(Intro i, IntroKind kind, [IntroMoment? m]) =>
      fits(i, kind) ? IntroDecision.granted(IntroPick(i, kind, m)) : null;

  final live = candidates.where(alive).toList();

  // 1. Contextual: the data says the feature is useful right now.
  for (final i in live) {
    if (i.whatsNew) continue;
    final m = signals.moments[i.id];
    if (m == null) continue;
    final due = i.perMoment ? momentDue(i, m) : freshOrBack(i);
    if (!due) continue;
    final g = grant(i, .contextual, m);
    if (g != null) return g;
  }

  // 2. First visit to the screen in front.
  for (final i in live) {
    if (!i.firstVisit || i.screen != request.screen) continue;
    if (rec(i).shows != 0) continue;
    final g = grant(i, .firstVisit);
    if (g != null) return g;
  }

  // 3. What an update added.
  for (final i in live) {
    if (!i.whatsNew) continue;
    final IntroMoment? m = signals.moments[i.id];
    final bool due;
    if (i.perMoment) {
      due = m != null && momentDue(i, m);
    } else {
      due = rec(i).shows == 0;
    }
    if (!due) continue;
    final g = grant(i, .whatsNew, m);
    if (g != null) return g;
  }

  bool plain(Intro i) =>
      !i.contextOnly &&
      !i.spotlight &&
      !i.whatsNew &&
      !i.perMoment &&
      // A first-visit intro is introduced by its visit, not the queue.
      !i.firstVisit;

  // 4. The queue: not shown yet.
  for (final i in live) {
    if (!plain(i) || rec(i).shows != 0) continue;
    final g = grant(i, .queue);
    if (g != null) return g;
  }

  // 5. Re-intro: shown before, still unused, due again.
  for (final i in live) {
    if (i.contextOnly || i.spotlight || i.whatsNew || i.perMoment) continue;
    if (!introCanReturn(i, rec(i), nowMs)) continue;
    final g = grant(i, .reintro);
    if (g != null) return g;
  }

  // 6. A spotlight, at most every few days: new ones first.
  final spot = budget.spotMs;
  if (spot == null || nowMs - spot >= introSpotlightEvery.inMilliseconds) {
    for (final fresh in [true, false]) {
      for (final i in live) {
        if (!i.spotlight) continue;
        if ((rec(i).shows == 0) != fresh) continue;
        if (!freshOrBack(i)) continue;
        final g = grant(i, .spotlight);
        if (g != null) return g;
      }
    }
  }

  return IntroDecision.refused(heldBy ?? IntroOutcome.nothingDue);
}
