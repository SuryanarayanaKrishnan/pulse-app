// The intro film's example figures (#673, #674): the cards are the demo
// household's own, and every derived figure adds up, so the five chapters
// tell one consistent story.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/data/demo_seed.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/film/scenes/film_demo.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  tearDown(() => DemoGate.db = null);

  test('the film shows the demo household\'s cards: same digits, same '
      'limits', () async {
    final demo = await openDemoHousehold(
      open: () => PulseDatabase(NativeDatabase.memory()),
      bundledCatalog: () async =>
          File('assets/catalog/cards.json').readAsStringSync(),
    );
    addTearDown(demo.close);
    DemoGate.db = demo;
    final c = ProviderContainer(
      overrides: [
        databaseHolderProvider.overrideWith(() => DatabaseHolder(demo)),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
      ],
    );
    addTearDown(c.dispose);
    final cards = await c.read(repositoryProvider).myCards();
    expect(
      {for (final k in cards) k.last4: k.limit},
      {for (final k in filmCards) k.last4: k.limit},
    );
  });

  test('Home\'s figures add up: card dues are the cards due before payday, '
      'and the safe pace is what is left over the days left', () {
    expect(filmCardDues, 3190 + 1240, reason: 'the two cards due in 14 days');
    expect(filmFree, filmBalance - filmBills - filmCardDues - filmGoals);
    expect(filmFree, 8610);
    expect(safePerDay(filmFree).round(), 615);
    for (final k in filmCards) {
      expect(k.owed, lessThan(k.limit), reason: k.name);
    }
  });

  test('the right card earns most, and is the card whose bill is next', () {
    expect(filmBestEarn, closeTo(9.30, 1e-9));
    expect(filmOtherEarn, closeTo(1.86, 1e-9));
    expect(filmBestEarn, greaterThan(filmOtherEarn));
    final best = filmCards[filmBestCard];
    expect(
      best.dueInDays,
      filmCards.map((k) => k.dueInDays).reduce((a, b) => a < b ? a : b),
    );
  });

  test('capture: one payment seen twice, the others once, and an email '
      'among the sources', () {
    expect(filmPayments.first.sources, [FilmSource.sms, FilmSource.email]);
    expect(filmPayments.first.cameFrom, 'Groceries · SMS + Email');
    expect(filmPayments.first.amountLabel, '\u2212214.50');
    expect(filmPayments[1].amountLabel, '\u221238');
    expect(filmPayments[2].amountLabel, '+22,000');
    expect(
      {for (final p in filmPayments) ...p.sources},
      FilmSource.values.toSet(),
      reason: 'every source the scene draws ends up in the list',
    );
  });

  test('every face name is plain, never a bank\'s brand', () {
    const banks = ['Mashreq', 'SIB', 'Tabby', 'Emirates', 'ADCB', 'FAB'];
    for (final k in filmCards) {
      for (final b in banks) {
        expect(k.name, isNot(contains(b)));
      }
    }
  });
}
