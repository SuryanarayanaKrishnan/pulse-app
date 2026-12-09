import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/pay_cycle.dart';
import 'package:pulse/core/engine/statement_parser.dart';
import 'package:pulse/data/local/statement_txns.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/providers.dart';

import 'flow_harness.dart';

/// Journey: a bank SMS (or wallet notification, or iPhone Shortcut) arrives ->
/// the payment is on the ledger -> it counts in the right budget cycle ->
/// Home, the Budget tab and the overview all move. Run for paydays and for
/// payments either side of midnight in Dubai, whatever zone the phone is in.
Future<Flow> _open({required DateTime now, int? payday}) => Flow.open(
  now: now,
  payday: payday,
  seed: (f) async {
    await f.repo.addCard(
      catalogId: 'enbd-skywards-infinite',
      last4: '1234',
      limit: 20000,
    );
  },
);

IngestInput _sms(String body, DateTime at, {String sender = 'ENBD'}) =>
    IngestInput(
      channel: TxnSource.sms,
      rawText: body,
      sender: sender,
      receivedAt: at,
    );

void main() {
  test(
    'an SMS purchase reaches the ledger, Budget, Home and overview',
    () async {
      final f = await _open(now: dubai(2026, 12, 2, 9), payday: 25);
      final pipe = f.c.read(ingestPipelineProvider)!;
      final out = await pipe.ingest(
        _sms(
          'Purchase of AED 45.00 with Credit Card ending 1234 at CARREFOUR, DUBAI.',
          dubai(2026, 12, 2, 8),
        ),
      );
      expect(out.status, IngestStatus.stored);
      f.refresh();

      final txs = await f.c.read(transactionsProvider.future);
      expect(txs.single.merchant, 'Carrefour');
      expect(txs.single.amount, 45.0);

      // 2 Dec with payday 25 is November's cycle; every surface must say so.
      final tab = await f.c.read(budgetPlanProvider.future);
      expect(tab.month, '2026-11-01');
      expect(tab.spentMinor, 4500);
      final home = await f.c.read(currentFlexPlanProvider.future);
      expect(home.spentMinor, 4500);
      final overview = await f.c.read(budgetProvider.future);
      expect(overview.spent, 45.0);
      final cash = await f.c.read(cashflowProvider.future);
      expect(cash.months.last.spend, 45.0);
    },
  );

  test(
    'the same purchase seen twice (SMS and wallet) is one payment',
    () async {
      final f = await _open(now: dubai(2026, 12, 2, 9));
      final pipe = f.c.read(ingestPipelineProvider)!;
      final at = dubai(2026, 12, 2, 8);
      final a = await pipe.ingest(
        _sms(
          'Purchase of AED 12.00 with Credit Card ending 1234 at STARBUCKS, DUBAI.',
          at,
        ),
      );
      await pipe.ingest(
        IngestInput(
          channel: TxnSource.googleWallet,
          appName: 'com.google.android.apps.walletnfcrel',
          title: 'Payment',
          rawText: 'Purchase of AED 12.00 at STARBUCKS with card ending 1234',
          receivedAt: at.add(const Duration(seconds: 20)),
        ),
      );
      expect(a.status, IngestStatus.stored);
      f.refresh();
      final txs = await f.c.read(transactionsProvider.future);
      expect(txs, hasLength(1), reason: 'one purchase, one row');
      expect((await f.c.read(budgetProvider.future)).spent, 12.0);
    },
  );

  test('an OTP message never reaches the ledger', () async {
    final f = await _open(now: dubai(2026, 12, 2, 9));
    final out = await f.c
        .read(ingestPipelineProvider)!
        .ingest(
          _sms(
            'Your OTP is 123456. Do not share. Purchase of AED 45.00 card ending 1234',
            dubai(2026, 12, 2, 8),
          ),
        );
    expect(out.status, IngestStatus.ignored);
    expect(await f.c.read(transactionsProvider.future), isEmpty);
  });

  test('a USD payment is converted at the daily rate and marked approximate', () async {
    final f = await _open(now: dubai(2026, 12, 2, 9));
    final out = await f.c
        .read(ingestPipelineProvider)!
        .ingest(
          _sms(
            'Purchase of USD 50.00 with Credit Card ending 1234 at AMAZON.COM.',
            dubai(2026, 12, 2, 10),
          ),
        );
    expect(out.status, IngestStatus.stored);
    f.refresh();
    final t = (await f.c.read(transactionsProvider.future)).single;
    expect(t.amount, closeTo(183.63, 0.01));
    expect(t.foreign!.currency, 'USD');
    expect(t.foreign!.amount, 50.0);
    expect(t.foreign!.approximate, isTrue);
    expect(
      (await f.c.read(budgetProvider.future)).spent,
      closeTo(183.63, 0.01),
    );
    expect((await f.c.read(budgetPlanProvider.future)).spentMinor, 18363);
    expect(
      (await f.c.read(cashflowProvider.future)).months.last.spend,
      closeTo(183.63, 0.01),
    );
    // The card is charged in AED too.
    f.c.invalidate(myCardsProvider);
    expect(
      (await f.c.read(myCardsProvider.future)).single.balance,
      closeTo(183.63, 0.01),
    );
  });

  test(
    'when the alert names the AED billed, that exact amount is used',
    () async {
      final f = await _open(now: dubai(2026, 12, 2, 9));
      await f.c
          .read(ingestPipelineProvider)!
          .ingest(
            _sms(
              'Purchase of USD 50.00 (AED 184.10) with Credit Card ending 1234 at AMAZON.COM.',
              dubai(2026, 12, 2, 10),
            ),
          );
      f.refresh();
      final t = (await f.c.read(transactionsProvider.future)).single;
      expect(t.amount, 184.10);
      expect(t.foreign!.approximate, isFalse);
      expect((await f.c.read(budgetProvider.future)).spent, 184.10);
    },
  );

  test('a currency with no rate is listed but not guessed into totals', () async {
    final f = await _open(now: dubai(2026, 12, 2, 9));
    await f.c
        .read(ingestPipelineProvider)!
        .ingest(
          _sms(
            'Purchase of XYZ 50.00 with Credit Card ending 1234 at SOMEWHERE.',
            dubai(2026, 12, 2, 10),
          ),
        );
    f.refresh();
    expect((await f.c.read(budgetProvider.future)).spent, 0.0);
  });

  // Payments around midnight Dubai on payday: the day is Dubai's, so 00:30 on
  // the 25th is the new cycle even though in UTC (and in a phone in another
  // zone) it is still the 24th.
  for (final (label, at, wantKey) in [
    ('23:50 on the 24th', dubai(2026, 11, 24, 23, 50), '2026-10-01'),
    ('00:10 on the 25th', dubai(2026, 11, 25, 0, 10), '2026-11-01'),
    ('23:50 on 31 Dec', dubai(2026, 12, 31, 23, 50), '2026-12-01'),
    ('00:10 on 1 Jan', dubai(2027, 1, 1, 0, 10), '2026-12-01'),
    ('00:10 on 25 Dec', dubai(2026, 12, 25, 0, 10), '2026-12-01'),
  ]) {
    test('payday 25, payment at $label lands in cycle $wantKey', () async {
      final f = await _open(now: dubai(2027, 1, 10, 9), payday: 25);
      await f.spend('Shop', 10, 'groceries', at: at);
      final plan = f.c.read(budgetPlanServiceProvider);
      final key = (await plan.view(DateTime.parse(wantKey))).month;
      final view = await plan.view(DateTime.parse(wantKey));
      expect(key, wantKey);
      expect(view.spentMinor, 1000, reason: 'in $wantKey');
      final c = payCycleOn(toDubaiDate(at), 25);
      expect(c.key, wantKey);
    });
  }

  test(
    'the statement\'s AED amount replaces the estimate everywhere',
    () async {
      final f = await _open(now: dubai(2026, 12, 2, 9));
      final pipe = f.c.read(ingestPipelineProvider)!;
      await pipe.ingest(
        _sms(
          'Purchase of USD 50.00 with Credit Card ending 1234 at AMAZON.COM.',
          dubai(2026, 12, 2, 10),
        ),
      );
      f.refresh();
      expect(
        (await f.c.read(transactionsProvider.future))
            .single
            .foreign!
            .approximate,
        isTrue,
      );

      final parsed = ParsedStatement(StatementKind.creditCard)
        ..last4 = '1234'
        ..lines.add(
          StatementLine(
            postedOn: const CalDate(2026, 12, 2),
            description: 'AMAZON.COM',
            amountMinor: 18700,
            direction: Direction.debit,
            foreignAmountMinor: 5000,
            foreignCurrency: 'USD',
          ),
        );
      await f.db
          .into(f.db.statements)
          .insert(const StatementsCompanion(id: Value('st1')));
      final r = await importStatementTransactions(
        f.db,
        pipe,
        statementId: 'st1',
        parsed: parsed,
      );
      expect(r.merged, 1);
      f.refresh();
      final t = (await f.c.read(transactionsProvider.future)).single;
      expect(t.amount, 187.0);
      expect(t.foreign!.approximate, isFalse);
      expect((await f.c.read(budgetProvider.future)).spent, 187.0);
      expect((await f.c.read(budgetPlanProvider.future)).spentMinor, 18700);
      f.c.invalidate(myCardsProvider);
      expect((await f.c.read(myCardsProvider.future)).single.balance, 187.0);
    },
  );
}
