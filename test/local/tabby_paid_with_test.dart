import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/tabby_instalments.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/local/own_transfers_store.dart';
import 'package:pulse/data/local/tabby_instalments_store.dart';
import 'package:pulse/data/models.dart';

/// #495: a Tabby plan paid from a SIB card is Tabby's debt, once, and names
/// the SIB card as what pays it. Synthetic cards and amounts only.
final _now = DateTime.utc(2026, 12, 10, 8);

Future<(PulseDatabase, LocalPulseRepository)> _rig() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = PulseDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final catalog = CatalogService(
    db: db,
    bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
  );
  await catalog.loadBundled();
  final pipeline = IngestPipeline(db, clock: () => _now);
  addTearDown(pipeline.dispose);
  return (
    db,
    LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      clock: () => _now,
    ),
  );
}

void main() {
  group('plan model', () {
    test('a matched payment names the card that paid it', () {
      final plan = InstalmentPlan(
        id: 'p1',
        merchant: 'Namshi',
        items: splitInstalments(
          totalMinor: 80000,
          first: const CalDate(2026, 12, 10),
        ),
      );
      final out = matchInstalmentPayments(
        [plan],
        [
          const InstalmentPayment(
            txId: 't1',
            amountMinor: 20000,
            on: CalDate(2026, 12, 10),
            cardId: 'sib',
          ),
        ],
      ).single;
      expect(out.paidWithCardId, 'sib');
      expect(out.remainingMinor, 60000);
      // A card the person picked is kept over a later payment's card.
      final kept = matchInstalmentPayments(
        [plan.withPaidWith('chosen')],
        [
          const InstalmentPayment(
            txId: 't1',
            amountMinor: 20000,
            on: CalDate(2026, 12, 10),
            cardId: 'sib',
          ),
        ],
      ).single;
      expect(kept.paidWithCardId, 'chosen');
    });

    test('the paying card survives a save, and old saves still load', () {
      final plan = InstalmentPlan(
        id: 'p1',
        merchant: 'Namshi',
        items: splitInstalments(
          totalMinor: 80000,
          first: const CalDate(2026, 12, 10),
        ),
        paidWithCardId: 'sib',
      );
      expect(InstalmentPlan.fromJson(plan.toJson())!.paidWithCardId, 'sib');
      final old = plan.toJson()..remove('paid_with');
      expect(InstalmentPlan.fromJson(old)!.paidWithCardId, isNull);
    });
  });

  test('Wealth: the plan is Tabby debt once, paid with the SIB card', () async {
    final (db, repo) = await _rig();
    final sib = await repo.addCard(
      catalogId: 'sib-cashback',
      last4: '1093',
      limit: 15000,
      owed: 1240,
    );
    await repo.addCard(
      catalogId: 'tabby-card',
      last4: '7710',
      limit: 5000,
      owed: 640,
    );
    await addInstalmentPlan(
      db,
      merchant: 'Namshi',
      totalMinor: 80000,
      first: const CalDate(2026, 12, 10),
    );
    // The first instalment, paid to Tabby from the SIB card.
    final tx = await repo.addManualTransaction(
      merchant: 'Tabby',
      amount: 200,
      category: SpendCategory.shopping,
      date: DateTime.utc(2026, 12, 10, 9),
      accountId: sib.id,
    );
    await detectOwnTransfer(db, tx.id);
    final plan = (await autoMarkInstalments(db)).single;
    expect(plan.paidWithCardId, sib.id);

    final owe = [
      for (final a in await repo.assets())
        if (a.isLiability) a,
    ];
    final tabbyPlan = owe.singleWhere((a) => a.id.startsWith('bnpl:'));
    expect(tabbyPlan.name, 'Tabby · Namshi');
    expect(tabbyPlan.value, 600);
    expect(tabbyPlan.note, 'Paid with SIB Cashback Credit Card');

    final sibRow = owe.singleWhere((a) => a.id == 'card:${sib.id}');
    expect(sibRow.name, 'SIB Cashback Credit Card');
    // The paid instalment is on the SIB card now, and only there.
    expect(sibRow.value, 1440);
    final tabbyCard = owe.singleWhere(
      (a) => a.id.startsWith('card:') && a.id != 'card:${sib.id}',
    );
    expect(tabbyCard.name, 'Tabby Card');
    expect(tabbyCard.note, 'Paid with SIB Cashback Credit Card');
    expect(owe.fold<double>(0, (s, a) => s + a.value), 1440 + 640 + 600);
    expect(owe.where((a) => a.name.contains('Tabby Tabby')), isEmpty);
    // Nothing of the plan is booked as SIB debt by name.
    expect(owe.where((a) => a.name.startsWith('SIB')), hasLength(1));
  });

  test('a paid-off plan is not debt any more', () async {
    final (db, repo) = await _rig();
    final p = await addInstalmentPlan(
      db,
      merchant: 'Tabby',
      totalMinor: 40000,
      first: const CalDate(2026, 11, 1),
    );
    for (var i = 0; i < 4; i++) {
      await setInstalmentPaid(
        db,
        p.id,
        i,
        paid: true,
        today: const CalDate(2026, 12, 1),
      );
    }
    expect(
      (await repo.assets()).where((a) => a.id.startsWith('bnpl:')),
      isEmpty,
    );
  });
}
