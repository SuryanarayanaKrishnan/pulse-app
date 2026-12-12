import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/user_edits.dart';
import 'package:pulse/data/api/api_exception.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';

final _now = DateTime.utc(2026, 3, 12, 8); // 12 March, Dubai

Future<LocalPulseRepository> _repo() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = PulseDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final catalog = CatalogService(
    db: db,
    bundled: () async =>
        File('test/fixtures/catalog/cards_small.json').readAsStringSync(),
  );
  await catalog.loadBundled();
  final pipeline = IngestPipeline(db, clock: () => _now);
  addTearDown(pipeline.dispose);
  return LocalPulseRepository(
    db: db,
    catalog: catalog,
    pipeline: pipeline,
    clock: () => _now,
  );
}

Future<TxRow> _row(LocalPulseRepository r, String id) =>
    (r.db.select(r.db.transactions)..where((t) => t.id.equals(id))).getSingle();

void main() {
  group('editTransaction (on-device ledger)', () {
    test(
      'name, amount and day change; the payment is marked as yours',
      () async {
        final r = await _repo();
        final t = await r.addManualTransaction(
          merchant: 'Example Cafe',
          amount: 30,
          category: SpendCategory.dining,
          date: DateTime(2026, 3, 3, 12),
        );
        expect(t.edited, isFalse);
        await r.editTransaction(
          t.id,
          merchant: '  Example Bistro ',
          amount: 42.5,
          date: DateTime(2026, 3, 1, 12),
        );
        final after = (await r.transactions()).single;
        expect(after.merchant, 'Example Bistro');
        expect(after.amount, 42.5);
        expect(after.date.toLocal().day, 1);
        expect(after.edited, isTrue);
        expect(after.reviewed, isTrue);
        final row = await _row(r, t.id);
        // The text as first captured stays.
        expect(row.merchantRaw, 'Example Cafe');
        final tags = (jsonDecode(row.tags) as List).cast<String>();
        expect(
          tags,
          containsAll([
            userEditedTag,
            editedMerchantTag,
            editedAmountTag,
            editedDateTag,
            '${editOrigAmountPrefix}3000:AED',
          ]),
        );
        // The new amount is what budgets count.
        final ov = await r.budgetOverview();
        final dining = ov.lines.where(
          (l) => l.category == SpendCategory.dining,
        );
        expect(dining.single.spent, 42.5);
      },
    );

    test('only what is given changes', () async {
      final r = await _repo();
      final t = await r.addManualTransaction(
        merchant: 'Example Taxi',
        amount: 20,
        category: SpendCategory.transport,
        date: DateTime(2026, 3, 3, 12),
      );
      await r.editTransaction(t.id, amount: 25);
      final after = (await r.transactions()).single;
      expect(after.merchant, 'Example Taxi');
      expect(after.amount, 25);
      expect(after.date, t.date);
      final tags = (jsonDecode((await _row(r, t.id)).tags) as List)
          .cast<String>();
      expect(tags, contains(editedAmountTag));
      expect(tags, isNot(contains(editedMerchantTag)));
      expect(tags, isNot(contains(editedDateTag)));
    });

    test('Undo puts it back exactly as it was', () async {
      final r = await _repo();
      final t = await r.addManualTransaction(
        merchant: 'Example Grocer',
        amount: 80,
        category: SpendCategory.groceries,
        date: DateTime(2026, 3, 3, 12),
      );
      final before = await _row(r, t.id);
      final undo = await r.editTransaction(
        t.id,
        merchant: 'Example Market',
        amount: 90,
        date: DateTime(2026, 3, 2, 12),
      );
      await r.undoTransactionEdit(undo);
      final back = await _row(r, t.id);
      expect(back.merchantNormalized, before.merchantNormalized);
      expect(back.amountMinor, before.amountMinor);
      expect(back.postedAt, before.postedAt);
      expect(back.tags, before.tags);
      expect(back.reviewed, before.reviewed);
      expect((await r.transactions()).single.edited, isFalse);
    });

    test('saving the same values marks nothing', () async {
      final r = await _repo();
      final t = await r.addManualTransaction(
        merchant: 'Example Shop',
        amount: 10,
        category: SpendCategory.shopping,
      );
      await r.editTransaction(t.id, merchant: 'Example Shop', amount: 10);
      expect((await r.transactions()).single.edited, isFalse);
    });

    test(
      'a blank name, a zero amount or a deleted payment is refused',
      () async {
        final r = await _repo();
        final t = await r.addManualTransaction(
          merchant: 'Example Shop',
          amount: 10,
          category: SpendCategory.shopping,
        );
        await expectLater(
          r.editTransaction(t.id, merchant: '  '),
          throwsA(isA<ApiException>()),
        );
        await expectLater(
          r.editTransaction(t.id, amount: 0),
          throwsA(isA<ApiException>()),
        );
        await r.deleteTransaction(t.id);
        await expectLater(
          r.editTransaction(t.id, amount: 5),
          throwsA(isA<ApiException>()),
        );
      },
    );

    test(
      'a payment in another currency takes the amount typed in AED',
      () async {
        final r = await _repo();
        final t = await r.addManualTransaction(
          merchant: 'Example Hotel',
          amount: 20,
          category: SpendCategory.travel,
        );
        // Made it a GBP payment the bank billed at AED 93.
        await (r.db.update(
          r.db.transactions,
        )..where((x) => x.id.equals(t.id))).write(
          TransactionsCompanion(
            currency: const Value('GBP'),
            amountMinor: const Value(2000),
            tags: Value(jsonEncode(['aed_billed:9300'])),
          ),
        );
        final shown = (await r.transactions()).single;
        expect(shown.foreign?.currency, 'GBP');
        final undo = await r.editTransaction(t.id, amount: 95);
        final after = (await r.transactions()).single;
        expect(after.amount, 95);
        expect(after.currency, 'AED');
        expect(after.foreign, isNull);
        final row = await _row(r, t.id);
        expect(row.currency, 'AED');
        expect(row.tags, contains('${editOrigAmountPrefix}2000:GBP'));
        await r.undoTransactionEdit(undo);
        final back = await _row(r, t.id);
        expect(back.currency, 'GBP');
        expect(back.amountMinor, 2000);
        expect(back.tags, contains('aed_billed:9300'));
      },
    );
  });

  group('editTransaction (demo data)', () {
    test('edits and Undo work in memory', () async {
      final r = MockPulseRepository(latency: Duration.zero);
      final t = await r.addManualTransaction(
        merchant: 'Example Cafe',
        amount: 30,
        category: SpendCategory.dining,
      );
      final undo = await r.editTransaction(
        t.id,
        merchant: 'Example Bistro',
        amount: 31,
        date: DateTime(2026, 1, 2),
      );
      var now = (await r.transactions()).firstWhere((x) => x.id == t.id);
      expect(now.merchant, 'Example Bistro');
      expect(now.amount, 31);
      expect(now.date, DateTime(2026, 1, 2));
      expect(now.edited, isTrue);
      await r.undoTransactionEdit(undo);
      now = (await r.transactions()).firstWhere((x) => x.id == t.id);
      expect(now.merchant, 'Example Cafe');
      expect(now.amount, 30);
      expect(now.edited, isFalse);
    });

    test('a blank name is refused', () async {
      final r = MockPulseRepository(latency: Duration.zero);
      final t = await r.addManualTransaction(
        merchant: 'Example Cafe',
        amount: 30,
        category: SpendCategory.dining,
      );
      await expectLater(
        r.editTransaction(t.id, merchant: ''),
        throwsA(isA<ApiException>()),
      );
    });
  });
}
