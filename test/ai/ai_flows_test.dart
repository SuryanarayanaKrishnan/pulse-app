import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/ai_review.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/engine/sms_parser.dart' show defaultParserRegistry;
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';

/// The real flows, on a real (in-memory) ledger, with only the model faked:
/// a bank text arrives on Android (SMS) or iPhone (Shortcut / notification),
/// the rules read it or the AI does, and later the twice-daily review looks
/// at what is still waiting for a tap.
const odd =
    'Dear customer, QAR 1,250.75 settled at BLUE FALCON CAFE using your Zeta Bank card ending 4821 on 25-NOV-2026. Bal 9,000.00 QAR.';
const odd2 =
    'Dear customer, QAR 30.00 settled at SHELL STATION using your Zeta Bank card ending 1111 on 26-NOV-2026. Bal 8,970.00 QAR.';
const oddJson =
    '{"is_transaction":true,"amount":"1250.75","currency":"QAR","direction":"debit","merchant":"BLUE FALCON CAFE","last4":"4821"}';
const readable =
    'Your Mashreq Cashback Card ending with 9333 was used for a purchase of AED 56.50 at CARREFOUR MOE on 25-NOV-2026 05:01 PM. Available limit is AED 32,596.10';
const otp = 'Your OTP is 123456. Do not share it with anyone. Zeta Bank.';

void main() {
  test('the unknown wording really is unknown to the rules', () {
    expect(defaultParserRegistry.parse(odd), isNull);
    expect(defaultParserRegistry.parse(odd2), isNull);
  });

  final now = DateTime.utc(2026, 11, 28, 8);
  // ZETA is a bank the person added ("Add a bank"); without that its texts
  // are from a stranger and are never read, by rules or by the model.
  setUpAll(() => defaultParserRegistry.setUserSenders(['ZETA']));
  tearDownAll(() => defaultParserRegistry.setUserSenders(const []));
  late PulseDatabase db;
  late MemoryKvStore kv;
  late FakeLocalModel model;
  late AiSmsFallback ai;
  late IngestPipeline pipeline;
  late LocalPulseRepository repo;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalog = CatalogService(
      db: db,
      bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
    );
    await catalog.loadBundled();
    // The cards the texts below are about (a text with no matching card waits
    // in "needs review" until one is added, which is tested elsewhere).
    for (final last4 in ['4821', '1111', '9333']) {
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: 'acc$last4',
              type: 'credit_card',
              name: 'Qwerty Gold $last4',
              institution: const Value('Qwerty'),
              last4: Value(last4),
            ),
          );
    }
    kv = MemoryKvStore();
    model = FakeLocalModel();
    ai = AiSmsFallback(model: model, store: LearnedTemplateStore(kv));
    pipeline = IngestPipeline(
      db,
      clock: () => now,
      aiFallback: (i) => ai.parse(
        i.rawText ?? '',
        sender: i.sender,
        institution: i.institution,
        receivedAt: i.receivedAt,
      ),
    );
    addTearDown(pipeline.dispose);
    repo = LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      clock: () => now,
    );
  });

  Future<List<TxRow>> stored() =>
      (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();

  var n = 0;
  Future<IngestOutcome> arrive(TxnSource ch, String text) => pipeline.ingest(
    IngestInput(
      channel: ch,
      rawText: text,
      externalId: 'm${n++}',
      receivedAt: now,
      sender: 'ZETA',
    ),
  );

  for (final ch in [
    (TxnSource.sms, 'Android SMS'),
    (TxnSource.notification, 'Android notification'),
    (TxnSource.appleShortcut, 'iPhone Shortcut'),
  ]) {
    test('${ch.$2}: a wording the rules miss is read by the AI, once', () async {
      model.queue(oddJson);
      final out = await arrive(ch.$1, odd);
      expect(out.status, IngestStatus.stored);
      final rows = await stored();
      expect(rows, hasLength(1));
      expect(rows.single.amountMinor, 125075);
      expect(rows.single.currency, 'QAR');
      expect(rows.single.merchantRaw, 'BLUE FALCON CAFE');
      expect(rows.single.source, ch.$1.wire);
      expect(ai.modelCalls, 1);

      // The same wording again (new numbers): learned, the model is not asked.
      final out2 = await arrive(ch.$1, odd2);
      expect(out2.status, IngestStatus.stored);
      expect(ai.modelCalls, 1);
      expect(await stored(), hasLength(2));
    });
  }

  test('rules first: a readable text never reaches the model', () async {
    final out = await arrive(TxnSource.sms, readable);
    expect(out.status, IngestStatus.stored);
    expect(ai.modelCalls, 0);
    expect(model.prompts, isEmpty);
  });

  test(
    'a one-time code is never sent to the model and stores nothing',
    () async {
      final out = await arrive(TxnSource.sms, otp);
      expect(out.status, isNot(IngestStatus.stored));
      expect(model.prompts, isEmpty);
      expect(await stored(), isEmpty);
    },
  );

  test(
    'AI off or failing: the text is simply not captured, nothing breaks',
    () async {
      model.ready = false;
      var out = await arrive(TxnSource.sms, odd);
      expect(out.status, isNot(IngestStatus.stored));
      model.ready = true; // ready but throws (nothing queued)
      out = await arrive(TxnSource.sms, odd.replaceAll('1,250.75', '9.99'));
      expect(out.status, isNot(IngestStatus.stored));
      expect(await stored(), isEmpty);
    },
  );

  test('the model cannot invent an amount that is not in the text', () async {
    model.queue(oddJson.replaceFirst('1250.75', '999.00'));
    final out = await arrive(TxnSource.sms, odd);
    expect(out.status, isNot(IngestStatus.stored));
    expect(await stored(), isEmpty);
  });

  group('twice-a-day review', () {
    late AiMemory memory;
    late AiChangeLog log;
    late List<SpendCategory> cats;
    late Transaction waiting;

    AiReviewer reviewer() => AiReviewer(
      model: model,
      repo: repo,
      log: log,
      memory: memory,
      clock: () => now,
    );

    setUp(() async {
      memory = AiMemory(kv, clock: () => now);
      log = AiChangeLog(kv);
      cats = await repo.categories();
      model.queue(oddJson);
      await arrive(TxnSource.sms, odd);
      final all = (await repo.transactionsPage(limit: 50)).items;
      waiting = all.single;
    });

    String pick(String label, {bool sure = true}) =>
        '{"category":"$label","sure":$sure}';

    test(
      'moves a waiting payment, logs it, and leaves confirmed ones alone',
      () async {
        if (waiting.reviewed) {
          await repo.setReviewed([waiting.id], false);
        }
        final target = cats.firstWhere(
          (c) => c.kind == CategoryKind.expense && c.id != waiting.category.id,
        );
        model.queue(pick(target.label));
        final r = await reviewer().run();
        expect(r.changed, 1);
        final after = (await repo.transactionsPage(limit: 50)).items.single;
        expect(after.category.id, target.id);
        final open = await log.open();
        expect(open.single.fromId, waiting.category.id);
        expect(open.single.toId, target.id);

        // Confirmed by the person: the next run does not even ask.
        await repo.setReviewed([waiting.id], true);
        final calls = model.prompts.length;
        expect((await reviewer().run()).changed, 0);
        expect(model.prompts.length, calls);
      },
    );

    test('an unsure, unknown or made-up category changes nothing', () async {
      await repo.setReviewed([waiting.id], false);
      for (final bad in [
        pick(cats.first.label, sure: false),
        pick('Spaceships'),
        'not json at all',
      ]) {
        model.queue(bad);
        final r = await reviewer().run();
        expect(r.changed, 0, reason: bad);
      }
      expect(await log.open(), isEmpty);
    });

    test(
      'Move it back restores the category, teaches a rule and remembers',
      () async {
        // The person (or a rule) had it under a real category before the AI.
        final original = cats.firstWhere(
          (c) => c.kind == CategoryKind.expense && c.id != 'other',
        );
        await repo.recategorise(waiting.id, original);
        await repo.setReviewed([waiting.id], false);
        final target = cats.firstWhere(
          (c) =>
              c.kind == CategoryKind.expense &&
              c.id != original.id &&
              c.id != 'other',
        );
        model.queue(pick(target.label));
        await reviewer().run();
        final change = (await log.open()).single;
        expect(change.fromId, original.id);

        await reviewer().putBack(change);
        final back = (await repo.transactionsPage(limit: 50)).items.single;
        expect(back.category.id, original.id);
        expect(back.reviewed, isTrue);
        expect(await log.open(), isEmpty);
        expect(
          (await memory.all()).any(
            (m) =>
                m.kind == MemoryKind.correction &&
                m.text.toLowerCase().contains('blue falcon cafe'),
          ),
          isTrue,
        );
        final rules = await repo.rules();
        expect(
          rules.any(
            (r) =>
                r.value.toLowerCase() == 'blue falcon cafe' &&
                r.category?.id == original.id,
          ),
          isTrue,
        );
      },
    );

    test('moving back to Other is remembered but makes no rule', () async {
      await repo.setReviewed([waiting.id], false);
      final target = cats.firstWhere(
        (c) =>
            c.kind == CategoryKind.expense &&
            c.id != waiting.category.id &&
            c.id != 'other',
      );
      model.queue(pick(target.label));
      await reviewer().run();
      await reviewer().putBack((await log.open()).single);
      expect(await repo.rules(), isEmpty);
      expect(await memory.all(), hasLength(1));
    });

    test('the corrections reach the next prompt', () async {
      await repo.setReviewed([waiting.id], false);
      await memory.add(MemoryKind.correction, 'BLUE FALCON CAFE is Eating out');
      model.queue(pick(cats.first.label, sure: false));
      await reviewer().run();
      expect(model.prompts.last, contains('BLUE FALCON CAFE is Eating out'));
    });
  });
}
