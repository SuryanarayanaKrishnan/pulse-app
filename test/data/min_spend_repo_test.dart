import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/ai/answer_builders.dart' show bestCardCard;
import 'package:pulse/data/card_util.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';

/// #733 through the on-device ledger and the bundled catalog: ADCB 365
/// Cashback pays 6% on dining, and nothing in a month under AED 5,000.
void main() {
  final now = DateTime(2026, 12, 11, 10);

  Future<LocalPulseRepository> open() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalog = CatalogService(
      db: db,
      bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
    );
    await catalog.loadBundled();
    final pipeline = IngestPipeline(db, clock: () => now);
    addTearDown(pipeline.dispose);
    return LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      clock: () => now,
    );
  }

  Future<void> spend(
    LocalPulseRepository repo,
    String cardId,
    double each,
  ) async {
    for (final day in [2, 5, 9]) {
      await repo.addManualTransaction(
        merchant: 'Sample Shop $day',
        amount: each,
        category: SpendCategory.shopping,
        date: DateTime(2026, 12, day, 12),
        accountId: cardId,
      );
    }
  }

  test('the best card is the one that will really pay', () async {
    final repo = await open();
    final gated = await repo.addCard(
      catalogId: 'adcb-365-cashback',
      last4: '1111',
    );
    final plain = await repo.addCard(catalogId: 'adcb-shukran', last4: '2222');

    var picks = await repo.bestCard(SpendCategory.dining, 100);
    expect(picks.first.cardId, plain.id);
    expect(picks.last.minLeft, 5000);
    expect(picks.last.minNote, contains('AED 5,000 more'));
    var cards = await repo.myCards();
    expect(rankCardsFor(cards, SpendCategory.dining).first.id, plain.id);
    expect(
      bestCardCard(picks, 'Dining', now)!.headline,
      contains(picks.first.name),
    );

    // AED 1,500 by day 11 is on course for about AED 4,200: still short.
    await spend(repo, gated.id, 500);
    picks = await repo.bestCard(SpendCategory.dining, 100);
    expect(picks.first.cardId, plain.id);
    expect(picks.last.minLeft, 3500);

    // AED 2,100 is on course for about AED 5,900: likely, so it leads.
    await spend(repo, gated.id, 200);
    picks = await repo.bestCard(SpendCategory.dining, 100);
    expect(picks.first.cardId, gated.id);
    expect(picks.first.earnsNow, isTrue);
    cards = await repo.myCards();
    expect(cards.firstWhere((c) => c.id == gated.id).earnsNow, isTrue);
  });
}
