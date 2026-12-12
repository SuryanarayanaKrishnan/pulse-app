import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/engine/which_card.dart' show ChainSpec;
import '../core/utils/app_clock.dart';
import 'providers.dart' show contentPacksProvider;

/// A default stacking combo or tip from the bundled card-intel set
/// (`assets/catalog/combos.json`, exported from the backend). Works offline
/// and without any cards.
/// One numbered step of how a money-flow combo works.
class ComboStep {
  const ComboStep({
    required this.text,
    required this.counted,
    this.whyNotCounted,
  });
  final String text;

  /// False when the step is shown but left out of the saving figure.
  final bool counted;
  final String? whyNotCounted;

  factory ComboStep.fromJson(Map<String, dynamic> j) => ComboStep(
    text: j['text'] as String,
    counted: j['counted'] as bool? ?? true,
    whyNotCounted: j['why_not_counted'] as String?,
  );
}

/// One line of a saving's working: what it earns or costs in a year, and how
/// sure we are of it.
class BreakdownLine {
  const BreakdownLine({
    required this.label,
    required this.yearlyAed,
    required this.kind,
    required this.confidence,
  });
  final String label;

  /// Positive earns, negative costs.
  final double yearlyAed;
  final String kind;

  /// verified | reported | community | unverified.
  final String confidence;

  factory BreakdownLine.fromJson(Map<String, dynamic> j) => BreakdownLine(
    label: j['label'] as String,
    yearlyAed: (j['yearly_aed'] as num).toDouble(),
    kind: j['kind'] as String? ?? 'earn',
    confidence: j['confidence'] as String? ?? 'unverified',
  );
}

class CardCombo {
  const CardCombo({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.cardIds,
    required this.tier,
    required this.severity,
    required this.confidence,
    this.validUntil,
    this.annualSavingAed,
    this.savingNote,
    this.confidenceText,
    this.lastConfirmed,
    this.sourceUrls = const [],
    this.steps = const [],
    this.breakdown = const [],
    this.chains = const [],
  });

  final String id;
  final String kind;
  final String title;
  final String body;
  final List<String> cardIds;

  /// `free` shows to everyone; `plus` is locked until entitled.
  final String tier;
  final String severity;
  final String confidence;
  final DateTime? validUntil;

  /// Estimated potential saving in AED a year, when the catalog gives enough
  /// to work one out. Null means no figure, and never zero.
  final double? annualSavingAed;

  /// How [annualSavingAed] was worked out and what it assumes.
  final String? savingNote;

  /// The server's own wording for how well the figures are backed, when the
  /// combo is a worked money flow.
  final String? confidenceText;

  /// The day someone last re-read this combo's sources, and those sources.
  final DateTime? lastConfirmed;
  final List<String> sourceUrls;

  /// Numbered steps of a money-flow combo, empty for plain tips.
  final List<ComboStep> steps;

  /// The saving's working, line by line. The figure is the sum of these.
  final List<BreakdownLine> breakdown;

  /// Spend-here, repay-there chains of a money-flow combo, priced against the
  /// user's own cards by the which-card engine.
  final List<ChainSpec> chains;

  bool get hasSaving => annualSavingAed != null && annualSavingAed! > 0;

  bool get isPlus => tier == 'plus';
  bool get isWarning => severity == 'warn';

  /// Plain wording for how sure we are. Never overstates a single report.
  String get confidenceLabel =>
      confidenceText ??
      switch (confidence) {
        'verified' => 'Verified',
        'corroborated' => 'Reported by several people',
        _ => 'Community report, not verified',
      };

  /// First sentence, for the locked teaser and list subtitles.
  String get headline {
    final i = body.indexOf('. ');
    return i < 0 ? body : body.substring(0, i + 1);
  }

  factory CardCombo.fromJson(Map<String, dynamic> j) => CardCombo(
    id: j['id'] as String,
    kind: j['kind'] as String? ?? 'combo',
    title: j['title'] as String,
    body: j['body'] as String? ?? '',
    cardIds: [
      for (final c in (j['card_ids'] as List? ?? const [])) c as String,
    ],
    tier: j['tier'] as String? ?? 'plus',
    severity: j['severity'] as String? ?? 'info',
    confidence: j['confidence'] as String? ?? 'reported',
    validUntil: DateTime.tryParse(j['valid_until'] as String? ?? ''),
    annualSavingAed: (j['annual_saving_aed'] as num?)?.toDouble(),
    savingNote: j['saving_note'] as String?,
    confidenceText: j['confidence_label'] as String?,
    lastConfirmed: DateTime.tryParse(j['last_confirmed'] as String? ?? ''),
    sourceUrls: [
      for (final u in (j['sources'] as List? ?? const [])) u as String,
    ],
    steps: [
      for (final s in (j['steps'] as List? ?? const []))
        ComboStep.fromJson(s as Map<String, dynamic>),
    ],
    breakdown: [
      for (final b in (j['breakdown'] as List? ?? const []))
        BreakdownLine.fromJson(b as Map<String, dynamic>),
    ],
    chains: [
      for (final c in (j['chains'] as List? ?? const []))
        ChainSpec.fromJson(
          Map<String, Object?>.from(c as Map),
          comboId: j['id'] as String,
        ),
    ],
  );
}

List<CardCombo> parseCombos(String source, {DateTime? now}) => parseComboDoc(
  Map<String, Object?>.from(jsonDecode(source) as Map),
  now: now,
);

/// Combos from an already-decoded document (the bundled file or the
/// `card_combos` pack). A malformed item is skipped, never fatal, so one bad
/// entry from the server cannot empty the list.
List<CardCombo> parseComboDoc(Map<String, Object?> doc, {DateTime? now}) {
  final today = now ?? AppClock.now();
  final raw = doc['items'] is List ? doc['items'] as List : const [];
  final parsed = <CardCombo>[];
  for (final j in raw) {
    try {
      parsed.add(CardCombo.fromJson(Map<String, dynamic>.from(j as Map)));
    } on Object {
      continue;
    }
  }
  final out = parsed
      .where(
        (c) =>
            c.validUntil == null ||
            !c.validUntil!.isBefore(
              DateTime(today.year, today.month, today.day),
            ),
      )
      .toList();
  return sortCombos(out);
}

/// Combos with a savings figure first, biggest saving first. Everything
/// without one (including warnings and caveats) follows, free before plus,
/// information before warnings. Stable otherwise.
List<CardCombo> sortCombos(List<CardCombo> items) {
  final indexed = items.indexed.toList();
  int rank(CardCombo c) => c.hasSaving ? 0 : 1;
  indexed.sort((a, b) {
    final x = a.$2, y = b.$2;
    var r = rank(x).compareTo(rank(y));
    if (r != 0) return r;
    if (x.hasSaving) {
      r = y.annualSavingAed!.compareTo(x.annualSavingAed!);
    } else {
      r = (x.isPlus ? 1 : 0).compareTo(y.isPlus ? 1 : 0);
      if (r == 0) r = (x.isWarning ? 1 : 0).compareTo(y.isWarning ? 1 : 0);
    }
    return r != 0 ? r : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// Picks the combos document to use: the downloaded `card_combos` pack when
/// it is well formed and at least as new as the bundled copy, else the
/// bundled copy. Pure; [pack] and [bundled] may be null or malformed.
Map<String, Object?>? pickComboDoc({
  Map<String, Object?>? pack,
  Map<String, Object?>? bundled,
}) {
  bool ok(Map<String, Object?>? d) => d != null && d['items'] is List;
  String asOf(Map<String, Object?> d) =>
      d['as_of'] is String ? d['as_of'] as String : '';
  if (!ok(pack)) return ok(bundled) ? bundled : null;
  if (!ok(bundled)) return pack;
  // ISO dates compare as strings.
  return asOf(pack!).compareTo(asOf(bundled!)) >= 0 ? pack : bundled;
}

/// Default combos, tips and caveats (mostly community intel). The backend
/// sends a fresh copy every day as the `card_combos` pack, so new and
/// retired items reach the phone without an app build; the bundled
/// `assets/catalog/combos.json` covers offline first runs.
final cardCombosProvider = FutureProvider<List<CardCombo>>((ref) async {
  Map<String, Object?>? bundled;
  try {
    bundled = Map<String, Object?>.from(
      jsonDecode(await rootBundle.loadString('assets/catalog/combos.json'))
          as Map,
    );
  } on Object {
    bundled = null;
  }
  Map<String, Object?>? pack;
  try {
    pack = ref.watch(contentPacksProvider).pack('card_combos');
  } on Object {
    pack = null;
  }
  final doc = pickComboDoc(pack: pack, bundled: bundled);
  if (doc == null) return const [];
  final fromDoc = parseComboDoc(doc);
  // A downloaded pack that parses to nothing while the bundled copy has
  // items is treated as bad data, not as "no combos".
  if (fromDoc.isEmpty && !identical(doc, bundled) && bundled != null) {
    return parseComboDoc(bundled);
  }
  return fromDoc;
});
