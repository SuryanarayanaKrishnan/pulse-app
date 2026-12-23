import 'package:material_ui/material_ui.dart';

import '../../core/entitlement/entitlement.dart';
import '../../core/entitlement/tier_copy.dart';
import 'film_chapter.dart';
import 'scenes/plus_any_sender_scene.dart';
import 'scenes/plus_ask_scene.dart';
import 'scenes/plus_card_intel_scene.dart';
import 'scenes/plus_compare_scene.dart';
import 'scenes/plus_mail_history_scene.dart';
import 'scenes/plus_reminders_scene.dart';
import 'scenes/plus_second_mailbox_scene.dart';
import 'scenes/plus_statements_scene.dart';
import 'scenes/plus_stay_free_scene.dart';

/// The Pulse Plus film (#675): what the paid tier adds, about five seconds a
/// chapter, ending on what stays free. It never shows a price: prices are
/// not decided, and the film explains what Plus does, not what it costs.
///
/// Nothing advertises a feature this build does not have. Each chapter names
/// the [PlusFeature] values it explains, by name, and is shown only when all
/// of them exist in the enum. The email chapters wait on the Gmail split
/// (#576): once its `mailFullHistory`, `mailAnySender`, `mailStatements`,
/// `secondMailbox` and `mailReminders` values land, their chapters appear
/// with no other change.

/// One chapter of the Plus film and what it needs to be shown.
@immutable
class PlusFilmEntry {
  const PlusFilmEntry({
    required this.id,
    required this.features,
    required this.title,
    required this.caption,
    required this.description,
    required this.short,
    required this.scene,
    this.introSummary,
  });

  /// Stable chapter id, for analytics and tests.
  final String id;

  /// Names of the [PlusFeature] values this chapter explains. The chapter
  /// is shown only when every one exists. Empty means always shown.
  final Set<String> features;

  final String title;
  final String caption;

  /// What a screen reader says for the picture.
  final String description;

  /// A few words for the intro's side-by-side picture, such as "Ask Pulse".
  final String short;

  /// How the intro film's closing caption names this feature, such as
  /// "receipts from any shop". Null leaves it out of that sentence.
  final String? introSummary;

  final FilmSceneBuilder scene;

  /// Whether every feature this chapter explains is in [available].
  bool isAvailable(Set<String> available) => available.containsAll(features);

  FilmChapter toChapter() => FilmChapter(
    id: id,
    title: title,
    caption: caption,
    description: description,
    scene: scene,
  );
}

/// The [PlusFeature] values this build has, by name.
Set<String> get availablePlusFeatures => {
  for (final f in PlusFeature.values) f.name,
};

/// [PlusFeature] values with no chapter of their own, and why. Every other
/// value must be explained by a chapter (a test checks), so a new paid
/// feature is never left out of the film by accident.
const plusFeaturesWithoutChapter = {
  // The on-device AI that Ask Pulse runs on; the Ask Pulse chapter covers
  // it, and the paywall does not list it on its own.
  'aiSummaries',
};

/// Id of the Plus film's last chapter, on what stays free.
const plusStayFreeChapterId = 'plus_stay_free';

/// Id of the intro film's closing chapter on Plus.
const morePlusChapterId = 'more_plus';

/// Every chapter the Plus film can have, in the order it plays. The last
/// one, on what stays free, needs no feature and always closes the film.
final List<PlusFilmEntry> plusFilmEntries = [
  PlusFilmEntry(
    id: 'plus_mail_history',
    features: const {'mailFullHistory'},
    title: 'Your full email history',
    caption:
        'Free reads bank and card alerts from the last 30 days on. '
        '$kPaidTierShortName reads back through the past 12 months.',
    description: PlusMailHistoryScene.description,
    short: 'Full email history',
    introSummary: 'your full email history',
    scene: (context, progress, settled) =>
        PlusMailHistoryScene(progress: progress, settled: settled),
  ),
  PlusFilmEntry(
    id: 'plus_any_sender',
    features: const {'mailAnySender'},
    title: 'Receipts from any shop',
    caption:
        'Not just bank alerts: receipts and invoices from any shop become '
        'payments.',
    description: PlusAnySenderScene.description,
    short: 'Receipts from any shop',
    introSummary: 'receipts from any shop',
    scene: (context, progress, settled) =>
        PlusAnySenderScene(progress: progress, settled: settled),
  ),
  PlusFilmEntry(
    id: 'plus_statements',
    features: const {'mailStatements'},
    title: 'Statements from email',
    caption:
        'Statement PDFs in your email open with the passwords saved on this '
        'phone, and come in by themselves.',
    description: PlusStatementsScene.description,
    short: 'Statements from email',
    introSummary: 'statements from email',
    scene: (context, progress, settled) =>
        PlusStatementsScene(progress: progress, settled: settled),
  ),
  PlusFilmEntry(
    id: 'plus_second_mailbox',
    features: const {'secondMailbox'},
    title: 'A second Gmail',
    caption: 'Add another Gmail, such as a work one, and both feed one list.',
    description: PlusSecondMailboxScene.description,
    short: 'A second Gmail',
    scene: (context, progress, settled) =>
        PlusSecondMailboxScene(progress: progress, settled: settled),
  ),
  PlusFilmEntry(
    id: 'plus_reminders',
    features: const {'mailReminders'},
    title: 'Renewal reminders',
    caption:
        'Renewals and policies in your email become reminders before they '
        'are due.',
    description: PlusRemindersScene.description,
    short: 'Renewal reminders',
    scene: (context, progress, settled) =>
        PlusRemindersScene(progress: progress, settled: settled),
  ),
  PlusFilmEntry(
    id: 'plus_ask',
    features: const {'assistant'},
    title: 'Ask Pulse, on this phone',
    caption:
        'Ask anything about your money, or have it do the steps. It always '
        'asks before changing anything.',
    description: PlusAskScene.description,
    short: 'Ask Pulse',
    introSummary: 'Ask Pulse',
    scene: (context, progress, settled) =>
        PlusAskScene(progress: progress, settled: settled),
  ),
  PlusFilmEntry(
    id: 'plus_card_intel',
    features: const {'nicheIntel'},
    title: 'Card intel that pays',
    caption:
        'Rare card combos, time-limited catches and offer changes, each dated '
        'and sourced.',
    description: PlusCardIntelScene.description,
    short: 'Card intel',
    introSummary: 'card intel',
    scene: (context, progress, settled) =>
        PlusCardIntelScene(progress: progress, settled: settled),
  ),
  PlusFilmEntry(
    id: plusStayFreeChapterId,
    features: const {},
    title: 'Free for everyone, always',
    caption: kStaysFreeLine,
    description: PlusStayFreeScene.description,
    short: 'Free for everyone',
    scene: (context, progress, settled) =>
        PlusStayFreeScene(progress: progress, settled: settled),
  ),
];

/// The chapters of [plusFilmEntries] whose features are all in [available]
/// (by default, the [PlusFeature] values this build has).
List<PlusFilmEntry> plusFilmEntriesFor([Set<String>? available]) {
  final have = available ?? availablePlusFeatures;
  return [
    for (final e in plusFilmEntries)
      if (e.isAvailable(have)) e,
  ];
}

/// The Plus film, built from the features this build has. Opened from the
/// paywall and Settings.
List<FilmChapter> plusChapters(
  BuildContext context, {
  Set<String>? available,
}) => [for (final e in plusFilmEntriesFor(available)) e.toChapter()];

/// How many features the intro's closing caption names at most.
const _introSummaryMax = 4;

/// The paid features the intro shows, in film order: those the intro's
/// caption names first, then the rest. The stay-free chapter is not a
/// feature.
List<PlusFilmEntry> _introOrder(Set<String> available) {
  final paid = [
    for (final e in plusFilmEntriesFor(available))
      if (e.id != plusStayFreeChapterId) e,
  ];
  return [
    for (final e in paid)
      if (e.introSummary != null) e,
    for (final e in paid)
      if (e.introSummary == null) e,
  ];
}

/// "A.", "A and B.", or "A, B, and C.", starting with a capital.
String _sentence(List<String> parts) {
  if (parts.isEmpty) return '';
  final body = switch (parts.length) {
    1 => parts.single,
    2 => '${parts[0]} and ${parts[1]}',
    _ => '${parts.sublist(0, parts.length - 1).join(', ')}, and ${parts.last}',
  };
  return '${body[0].toUpperCase()}${body.substring(1)}.';
}

/// The intro film's closing chapter (six seconds): free and Plus side by
/// side, the Plus features this build has, and a "See what Plus adds" link
/// when [onSeePlus] is given. No price and no buy button.
///
/// [onSeePlus] runs with the player's context, so it can open a route (the
/// Plus film).
FilmChapter morePlusChapter(
  BuildContext context, {
  Set<String>? available,
  void Function(BuildContext context)? onSeePlus,
}) {
  final have = available ?? availablePlusFeatures;
  final order = _introOrder(have);
  final summaries = [
    for (final e in order)
      if (e.introSummary != null) e.introSummary!,
  ].take(_introSummaryMax).toList();
  final paid = [for (final e in order) e.short]
      .take(PlusCompareScene.maxRows)
      .toList();
  final free = kAlwaysFreeShort.take(PlusCompareScene.maxRows).toList();
  return FilmChapter(
    id: morePlusChapterId,
    title: 'More with $kPaidTierName',
    caption: summaries.isEmpty ? kStaysFreeLine : _sentence(summaries),
    description:
        'Two columns side by side. Free: ${free.join(', ')}. '
        '$kPaidTierShortName adds: ${paid.join(', ')}.',
    duration: const Duration(seconds: 6),
    action: onSeePlus == null
        ? null
        : FilmAction(
            key: const Key('film_see_plus'),
            label: 'See what $kPaidTierShortName adds',
            onPressed: onSeePlus,
          ),
    scene: (context, progress, settled) => PlusCompareScene(
      progress: progress,
      settled: settled,
      freeTitle: 'Free',
      free: free,
      paidTitle: kPaidTierShortName,
      paid: paid,
    ),
  );
}
