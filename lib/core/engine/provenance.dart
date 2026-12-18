/// Where a detail came from and how sure Pulse is of it, in plain words
/// (#340): "From a bank text · sure", "From an email · check this", or
/// "You set this" once the person changed it. Detection is a draft; a value
/// the person set is theirs and is never called a guess.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'everything_found.dart' show FoundSource;
import 'review.dart' show unsureBelow;

/// How sure Pulse is of a detected value.
enum Sureness {
  sure('sure'),
  fairlySure('fairly sure'),
  check('check this');

  const Sureness(this.words);
  final String words;
}

/// At or above this, a detected value is "sure".
const sureAtOrAbove = 0.85;

/// [confidence] (0 to 1) in three plain steps; below [unsureBelow] (the
/// review queue's own line) asks the person to check it.
Sureness surenessOf(double confidence) {
  if (confidence >= sureAtOrAbove) return Sureness.sure;
  if (confidence >= unsureBelow) return Sureness.fairlySure;
  return Sureness.check;
}

/// The noun for one source, as it reads after "From": "a bank text".
String sourceNoun(FoundSource s) => switch (s) {
  FoundSource.sms => 'a bank text',
  FoundSource.email => 'an email',
  FoundSource.receipt => "the shop's receipt email",
  FoundSource.statement => 'your statement',
  FoundSource.wallet => 'a wallet tap',
  FoundSource.voice => 'what you said',
  FoundSource.imported => 'your import',
  FoundSource.manual => 'you',
};

/// The sources in a stable order, the most trustworthy first: the bank's
/// own statement, then its texts, emails, wallet taps, imports and voice.
const _trustOrder = [
  FoundSource.statement,
  FoundSource.sms,
  FoundSource.email,
  FoundSource.receipt,
  FoundSource.wallet,
  FoundSource.imported,
  FoundSource.voice,
  FoundSource.manual,
];

/// The known sources among [wires] (stored channel names), most trusted
/// first, each once. Unknown names are left out rather than guessed.
List<FoundSource> sourcesFromWires(Iterable<String> wires) {
  final set = {for (final w in wires) ?FoundSource.fromWire(w)};
  return [
    for (final s in _trustOrder)
      if (set.contains(s)) s,
  ];
}

/// "From a bank text", "From a bank text and an email", "From your
/// statement, a bank text and an email"; "Added by you" when the person
/// typed it. Null when no source is known.
String? sourcesPhrase(List<FoundSource> sources) {
  final auto = [
    for (final s in sources)
      if (s != FoundSource.manual) s,
  ];
  if (auto.isEmpty) {
    return sources.contains(FoundSource.manual) ? 'Added by you' : null;
  }
  final nouns = [for (final s in auto) sourceNoun(s)];
  final list = nouns.length == 1
      ? nouns.single
      : '${nouns.sublist(0, nouns.length - 1).join(', ')} and ${nouns.last}';
  return 'From $list';
}

/// One detail's origin: the sources that saw it, how sure Pulse is, or that
/// the person set it.
class FieldOrigin {
  const FieldOrigin({
    this.sources = const [],
    this.sureness,
    this.byYou = false,
  });

  final List<FoundSource> sources;

  /// Null when Pulse has no measure for it (the line then names the source
  /// alone).
  final Sureness? sureness;

  /// The person changed or confirmed it: it wins over detection.
  final bool byYou;

  /// Typed in by the person (no automatic source at all).
  bool get handAdded =>
      sources.isNotEmpty && sources.every((s) => s == FoundSource.manual);

  /// The line shown under the detail, or null when there is nothing honest
  /// to say (no known source and not set by the person).
  String? get words {
    if (byYou) return 'You set this';
    final from = sourcesPhrase(sources);
    if (from == null) return null;
    if (handAdded || sureness == null) return from;
    return '$from · ${sureness!.words}';
  }
}

/// The origin of a detail read from [wires] at [confidence] (null when there
/// is no measure), or the person's own when [byYou].
FieldOrigin fieldOrigin({
  required Iterable<String> wires,
  double? confidence,
  bool byYou = false,
}) => FieldOrigin(
  sources: sourcesFromWires(wires),
  sureness: confidence == null ? null : surenessOf(confidence),
  byYou: byYou,
);

/// How sure Pulse is that a found series repeats: three or more charges at
/// one price is sure, two (or a price that moves) is fairly sure, one is a
/// guess to check.
double seriesConfidence({required int occurrences, required bool fixed}) {
  if (occurrences >= 3 && fixed) return 0.9;
  if (occurrences >= 2) return 0.7;
  return 0.4;
}
