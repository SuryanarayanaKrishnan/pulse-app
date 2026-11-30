import 'capture_source.dart';

/// What Home says about auto-capture right now.
enum AutoCaptureCardKind {
  /// Nothing to say.
  none,

  /// Nothing set up yet: offer the guide. Never blocks anything.
  start,

  /// The first capture just arrived: "Auto-capture working ✓", once.
  working,

  /// The person finished a guide but nothing arrived after a day.
  checkSetup,

  /// Something works; offer the next path.
  next,
}

class AutoCaptureCardState {
  const AutoCaptureCardState(this.kind, [this.source]);
  final AutoCaptureCardKind kind;

  /// The path to open (start, checkSetup, next) or that just worked.
  final CaptureSource? source;

  static const none = AutoCaptureCardState(AutoCaptureCardKind.none);
}

/// How long after finishing a guide before Home asks if it worked.
const Duration checkSetupAfter = Duration(hours: 24);

/// Pure rules for the Home card, in the order auto-capture is offered.
AutoCaptureCardState evaluateAutoCaptureCard({
  required List<CaptureSource> paths,
  required Map<CaptureSource, DateTime?> firstSeen,
  required Map<CaptureSource, DateTime?> guideDone,
  required DateTime? snoozedUntil,
  required bool workingAcked,
  required DateTime now,
}) {
  final working = [
    for (final s in paths)
      if (firstSeen[s] != null) s,
  ];
  final unseen = [
    for (final s in paths)
      if (firstSeen[s] == null) s,
  ];

  if (working.isNotEmpty && !workingAcked) {
    return AutoCaptureCardState(AutoCaptureCardKind.working, working.first);
  }
  if (snoozedUntil != null && snoozedUntil.isAfter(now)) {
    return AutoCaptureCardState.none;
  }
  if (unseen.isEmpty) return AutoCaptureCardState.none;

  // A guide was finished at least a day ago and that path still has nothing.
  for (final s in unseen) {
    final done = guideDone[s];
    if (done != null && now.difference(done) >= checkSetupAfter) {
      return AutoCaptureCardState(AutoCaptureCardKind.checkSetup, s);
    }
  }
  if (working.isEmpty) {
    return AutoCaptureCardState(AutoCaptureCardKind.start, unseen.first);
  }
  return AutoCaptureCardState(AutoCaptureCardKind.next, unseen.first);
}
