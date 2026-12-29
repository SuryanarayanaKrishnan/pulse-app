import 'package:material_ui/material_ui.dart';

import '../../core/utils/plural.dart';
import 'film_chapter.dart';
import 'scenes/capture_scene.dart';
import 'scenes/cards_scene.dart';
import 'scenes/film_demo.dart';
import 'scenes/pocket_scene.dart';
import 'scenes/privacy_scene.dart';
import 'scenes/right_card_scene.dart';

/// Stable chapter ids of the intro film, for analytics and tests.
abstract final class IntroChapterIds {
  static const autoCapture = 'auto_capture';
  static const cards = 'cards';
  static const safeToSpend = 'safe_to_spend';
  static const rightCard = 'right_card';
  static const privacy = 'privacy';

  static const all = [autoCapture, cards, safeToSpend, rightCard, privacy];
}

/// The intro film's first five chapters (#673, #674): what Pulse does,
/// drawn live from the app's own widgets and the demo household's figures.
/// The Pulse Plus chapter (#675) follows them; where the film shows is
/// #676.
///
/// [context] is the context the film is built in; the chapters read
/// nothing from it today, and take it so wording can follow the person's
/// settings later without changing every caller.
List<FilmChapter> introChapters(BuildContext context) => [
  FilmChapter(
    id: IntroChapterIds.autoCapture,
    title: 'Payments fill themselves in',
    caption:
        'From bank texts, emails, Wallet taps and statements. Matched up, '
        'so each payment counts once.',
    duration: const Duration(seconds: 7),
    description: _captureDescription(),
    scene: (context, progress, settled) =>
        CaptureScene(progress: progress, settled: settled),
  ),
  FilmChapter(
    id: IntroChapterIds.cards,
    title: 'All your cards, one place',
    caption: 'Balances, due dates and cashback earned, card by card.',
    duration: const Duration(seconds: 6),
    description: _cardsDescription(),
    scene: (context, progress, settled) =>
        CardsScene(progress: progress, settled: settled),
  ),
  FilmChapter(
    id: IntroChapterIds.safeToSpend,
    title: 'Your number for today',
    caption:
        "Bills, card dues and goals come off first. What's left is safe to "
        'spend.',
    duration: const Duration(seconds: 7),
    description: _pocketDescription(),
    scene: (context, progress, settled) =>
        PocketScene(progress: progress, settled: settled),
  ),
  FilmChapter(
    id: IntroChapterIds.rightCard,
    title: 'The right card, every time',
    caption:
        'Pulse names the card that earns most, and reminds you before a bill '
        'is due.',
    duration: const Duration(seconds: 6),
    description: _rightCardDescription(),
    scene: (context, progress, settled) =>
        RightCardScene(progress: progress, settled: settled),
  ),
  FilmChapter(
    id: IntroChapterIds.privacy,
    title: 'Private by design',
    caption:
        'Your money is kept on this phone, encrypted. Mail and statements '
        'are read here too.',
    description: _privacyDescription(),
    scene: (context, progress, settled) =>
        PrivacyScene(progress: progress, settled: settled),
  ),
];

// What a screen reader says for each picture: what it shows, in plain
// words, without repeating the title or caption. Built from the same
// figures the scenes draw.

String _captureDescription() {
  final [first, second, third] = filmPayments;
  return 'Four sources, bank texts, emails, Wallet taps and statements, '
      'feed one list. A ${first.merchant.toLowerCase()} payment of '
      '${aedFils(-first.amount)} arrives as a bank text and as an email, '
      'shows twice for a moment, then becomes one row marked '
      '${first.sources.length} sources. A ${second.merchant.toLowerCase()} '
      'of ${aedWhole(-second.amount)} from a Wallet tap and a '
      '${third.merchant.toLowerCase()} of ${aedWhole(third.amount)} from a '
      'statement join it.';
}

String _cardsDescription() {
  final rows = [
    for (final k in filmCards)
      '${k.name} ending ${k.last4}: ${aedWhole(k.owed)} of '
          '${aedWhole(k.limit)} used, ${k.dueLabel.toLowerCase()}, '
          '${aedFils(k.cashback)} cashback this cycle.',
  ];
  return 'Three example cards fan out into a list. ${rows.join(' ')}';
}

String _pocketDescription() =>
    "Pulse's Home card. Bills of ${aedWhole(filmBills)}, card dues of "
    '${aedWhole(filmCardDues)} and goals of ${aedWhole(filmGoals)} come off '
    '${aedWhole(filmBalance)}, leaving ${aedWhole(filmFree)} free until '
    'payday in ${counted(filmDaysLeft, 'day')}: a safe pace of '
    '${aedWhole(safePerDay(filmFree).round())} a day.';

String _rightCardDescription() {
  final best = filmCards[filmBestCard];
  return 'At a supermarket, a ${aedWhole(filmShopAmount)} shop. Pulse '
      'suggests the ${best.name} ending ${best.last4}, which earns '
      '${aedFils(filmBestEarn)} here, against ${aedFils(filmOtherEarn)} on '
      'another card. Then a reminder: the ${best.name} bill of '
      '${aedWhole(best.owed)} is ${best.dueLabel.toLowerCase()}.';
}

String _privacyDescription() {
  final stays = [
    for (final f in privacyFacts)
      if (!f.cloud) '${f.title}: ${f.detail.toLowerCase()}.',
  ];
  final leaves = [
    for (final f in privacyFacts)
      if (f.cloud) '${f.title}: ${f.detail.toLowerCase()}.',
  ];
  return 'A phone with a lock. ${stays.join(' ')} Set apart: '
      '${leaves.join(' ')}';
}
