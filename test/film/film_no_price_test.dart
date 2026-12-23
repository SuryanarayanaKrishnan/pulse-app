// No film shows a price (#675, #671). Prices are not decided, and the paywall
// still holds placeholder figures, so the films explain what Pulse Plus does
// and never what it costs. This reads the film sources themselves, so a
// price can not slip in through a new scene or a copy change.
//
// Two levels:
// * Every file under lib/features/film/ never touches the paywall's offers
//   or prices and never writes a price with a period ("AED 19 / month").
//   Intro scenes may still show made-up spending, such as a coffee in AED.
// * The Plus film's own files, and the routes that open the films, show no
//   amount of money at all, so nothing in them can read as a price.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The paywall's offers and anything that reads them.
final _offers = RegExp(r'\bplusOffers\b|\bpriceAed\b|\bPlusOffer\b');

/// A price with a period: an amount per month or year, or a bare "/month".
final _pricePerPeriod = RegExp(
  r'(\b(AED|INR|Rs\.?|Dhs?)|[₹$€£])\s?[\d][\d,.]*\s*(/|a\s|per\s|every\s)\s*'
  r'(mo|month|yr|year)|/\s?(mo|month|yr|year)\b',
  caseSensitive: false,
);

/// Any amount of money, or code that formats one.
final _anyMoney = RegExp(
  r'\b(AED|INR|Rs\.?|Dhs?)\s?\d|[₹]|\d\s?(AED|INR)\b|\bMoney\.|'
  r'\bfree trial\b',
  caseSensitive: false,
);

List<File> _dartFiles(String dir) =>
    Directory(dir)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

/// The Plus film's files and the files that place films on screen.
bool _isPlusOrPlacement(File f) {
  final name = f.uri.pathSegments.last;
  return name == 'plus_film.dart' ||
      name == 'film_routes.dart' ||
      (f.path.contains('/scenes/') && name.startsWith('plus_'));
}

Iterable<String> _hits(File f, RegExp re) sync* {
  final lines = f.readAsLinesSync();
  for (var i = 0; i < lines.length; i++) {
    if (re.hasMatch(lines[i])) yield '${f.path}:${i + 1}: ${lines[i].trim()}';
  }
}

void main() {
  final films = _dartFiles('lib/features/film');

  test('the patterns catch what they are for', () {
    for (final s in [
      'AED 19 / month',
      'AED 149 a year',
      '₹999/yr',
      "'/month'",
      'Rs. 99 per month',
    ]) {
      expect(_pricePerPeriod.hasMatch(s), isTrue, reason: s);
    }
    for (final s in ['AED 19', '₹ 999', 'INR 99', 'Money.aed(x)', '19 AED']) {
      expect(_anyMoney.hasMatch(s), isTrue, reason: s);
    }
    for (final s in ['plusOffers.first', 'o.priceAed', 'PlusOffer(']) {
      expect(_offers.hasMatch(s), isTrue, reason: s);
    }
    for (final s in [
      'Free reads alerts from the last 30 days on.',
      'Reads back through the past 12 months.',
      'Invoice · Subscriptions',
    ]) {
      expect(_pricePerPeriod.hasMatch(s), isFalse, reason: s);
      expect(_anyMoney.hasMatch(s), isFalse, reason: s);
    }
  });

  test('the film sources are where this test looks', () {
    expect(films, isNotEmpty);
    expect(films.where(_isPlusOrPlacement), isNotEmpty);
  });

  test('no film file reads the paywall offers or prices', () {
    final hits = [for (final f in films) ..._hits(f, _offers)];
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  test('no film file writes a price with a period', () {
    final hits = [for (final f in films) ..._hits(f, _pricePerPeriod)];
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  test('the Plus film and the film routes show no amount of money', () {
    final hits = [
      for (final f in films.where(_isPlusOrPlacement)) ..._hits(f, _anyMoney),
    ];
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}
