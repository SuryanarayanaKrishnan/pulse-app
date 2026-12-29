import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/ai/answer_builders.dart' show balancesCard;
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/statement_parser.dart';
import 'package:pulse/core/engine/types.dart' show Direction;
import 'package:pulse/data/card_face_summary.dart';
import 'package:pulse/data/card_glance.dart';
import 'package:pulse/data/card_util.dart';
import 'package:pulse/data/local/card_dues_store.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/local/statement_service.dart';
import 'package:pulse/data/local/statement_txns.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/why_number.dart';
import 'package:pulse/data/widget_snapshot.dart';

/// #727: a bill is owing, paid, or not in yet. "Not in yet" never reads as
/// paid, and a statement that names an amount sets it.
void main() {
  final now = DateTime(2026, 12, 11, 10);
  late PulseDatabase db;
  late LocalPulseRepository repo;
  late IngestPipeline pipeline;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalog = CatalogService(
      db: db,
      bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
    );
    await catalog.loadBundled();
    pipeline = IngestPipeline(db, clock: () => now);
    addTearDown(pipeline.dispose);
    repo = LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      clock: () => now,
    );
  });

  Future<CreditCard> add({String last4 = '1234', int? dueDay}) async =>
      repo.addCard(
        catalogId: (await repo.cardCatalog())
            .firstWhere((c) => c.issuer == 'Emirates NBD')
            .id,
        last4: last4,
        dueDay: dueDay,
      );

  ParsedStatement statement({
    CalDate? due = const CalDate(2027, 1, 5),
    int? closing = 306900,
    String last4 = '1234',
  }) => ParsedStatement(StatementKind.creditCard)
    ..institution = 'enbd'
    ..last4 = last4
    ..periodStart = const CalDate(2026, 11, 11)
    ..periodEnd = const CalDate(2026, 12, 10)
    ..statementDate = const CalDate(2026, 12, 10)
    ..dueDate = due
    ..closingMinor = closing
    ..minDueMinor = 15345
    ..lines.add(
      StatementLine(
        postedOn: const CalDate(2026, 11, 20),
        description: 'SAMPLE SHOP',
        amountMinor: 306900,
        direction: Direction.debit,
      ),
    );

  Future<String> store(ParsedStatement p) async {
    await db
        .into(db.statements)
        .insert(
          StatementsCompanion.insert(
            id: 's1',
            institution: const Value('enbd'),
            kind: const Value('credit_card'),
            parseStatus: const Value('parsed'),
            periodEnd: Value(p.periodEnd?.toIso()),
            closingBalanceMinor: Value(p.closingMinor),
            summary: Value(jsonEncode(summaryJson(p))),
          ),
        );
    await recordStatementDue(db, p, 'enbd');
    await importStatementTransactions(
      db,
      pipeline,
      statementId: 's1',
      parsed: p,
      institution: 'enbd',
    );
    return 's1';
  }

  CardFaceSummary face(CreditCard k) =>
      cardFaceSummary(cardGlances(cards: [k], today: now).single);

  test('a new card with a due day and no bill is not paid up', () async {
    final k = await add(dueDay: 5);
    expect(k.billState, BillState.unknown);
    final s = face(k);
    expect(s.state, CardDueState.billUnknown);
    expect(s.dueChip, 'Bill not in yet, due 5 Jan');
    expect(s.semantics, isNot(contains('Paid')));
    expect(s.minLabel, isNot('No minimum due'));
    expect(
      nextCardBill([k], today: now),
      endsWith(', bill not in yet, due 5 Jan'),
    );
    expect(dueInfo(k, today: now).nudge, contains('not in yet'));
    final a = balancesCard([k], now)!;
    expect(a.headline, isNot(contains('AED 0')));
    expect('${a.headline} ${a.lead}', contains('in yet'));
  });

  test('a new card with no due day says the bill is not in yet', () async {
    final s = face(await add());
    expect(s.dueChip, 'Bill not in yet · add due day');
  });

  test('an imported statement sets the amount, minimum and due date', () async {
    await add();
    await store(statement());
    final k = (await repo.myCards()).single;
    expect(k.billState, BillState.owing);
    expect(k.totalDue, 3069);
    expect(k.minDue, 153.45);
    expect(k.dueDate, DateTime(2027, 1, 5));
    expect(k.hasDueDate, isTrue);
    // What you owe is at least the unpaid bill, so no screen says AED 0.
    expect(k.balance, 3069);
    expect(face(k).dueChip, 'Due in 25d · AED 3,069');
    expect(whyCardDues([k]).total, 3069);
  });

  test('paying the bill makes it paid up, a part payment does not', () async {
    final k = await add();
    await store(statement());
    await repo.markCardPaid(accountId: k.id, amount: 1000);
    var c = (await repo.myCards()).single;
    expect(c.billState, BillState.owing);
    expect(c.totalDue, 2069);
    expect(c.minDue, 0);
    expect(dueInfo(c, today: now).minKnown, isTrue);
    await repo.markCardPaid(accountId: k.id, amount: 2069);
    c = (await repo.myCards()).single;
    expect(c.billState, BillState.paid);
    expect(face(c).dueChip, 'Paid up');
  });

  test('a statement of zero is paid up; one with no amount is not', () async {
    await add();
    await store(statement(closing: 0));
    expect((await repo.myCards()).single.billState, BillState.paid);
  });

  test('a statement with no amount keeps the bill unknown', () async {
    await add();
    await store(statement(closing: null));
    final k = (await repo.myCards()).single;
    expect(k.billState, BillState.unknown);
    expect(k.dueDate, DateTime(2027, 1, 5));
  });

  test('a statement with no due date uses the card\'s own due day', () async {
    await add(dueDay: 3);
    await store(statement(due: null));
    final k = (await repo.myCards()).single;
    expect(k.totalDue, 3069);
    expect(k.dueDate, DateTime(2027, 1, 3));
  });

  test('the card set by hand gets the statement\'s bill', () async {
    final k = await add(last4: '9999');
    final id = await store(statement());
    expect((await repo.myCards()).single.billState, BillState.unknown);
    await repo.setStatementCard(id, k.id);
    final c = (await repo.myCards()).single;
    expect(c.totalDue, 3069);
    expect(c.dueDate, DateTime(2027, 1, 5));
  });

  test('a card added after its statement gets the bill', () async {
    await store(statement());
    await add();
    expect((await repo.myCards()).single.totalDue, 3069);
  });

  test('an old bill is not read as this month\'s', () async {
    await add(dueDay: 5);
    await store(statement(due: const CalDate(2026, 12, 5)));
    final k = (await repo.myCards()).single;
    expect(k.billState, BillState.unknown);
    expect(k.dueDate, DateTime(2027, 1, 5));
  });

  test('spending without a bill is spending, never the bill', () {
    final k = CreditCard(
      id: 'k',
      issuer: 'Sample Bank',
      name: 'Card',
      last4: '1111',
      network: CardNetwork.visa,
      gradient: const [Color(0xFF000000), Color(0xFF111111)],
      limit: 10000,
      balance: 3069,
      dueDate: DateTime(2027, 1, 5),
      minDue: 0,
      rewardsLabel: '',
      rewardPoints: 0,
      rewardValueAed: 0,
      categoryRates: const {},
    );
    final s = face(k);
    expect(s.dueChip, 'Bill not in yet, due 5 Jan');
    expect(s.semantics, contains('AED 3,069 spent'));
    expect(
      whyCardDues([k]).sections.single.rows.single.subtitle,
      startsWith('Spent so far, bill not in yet'),
    );
  });
}
