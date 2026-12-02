import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/card_ranking.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';

import 'flow_harness.dart';

Future<Flow> _withCard(DateTime now, int payday) => Flow.open(
  now: now,
  payday: payday,
  seed: (f) async {
    await f.repo.addBankAccount(
      bank: 'Mashreq',
      name: 'Neo',
      kind: BankAccountKind.current,
      balance: 30000,
    );
    await f.repo.addCard(
      catalogId: 'enbd-skywards-infinite',
      last4: '1234',
      limit: 20000,
      statementDay: 12,
      dueDay: 5,
      owed: 1000,
    );
  },
);

void main() {
  test(
    'adding a card then a purchase SMS moves the balance and the wallet',
    () async {
      final f = await _withCard(dubai(2026, 12, 2, 9), 25);
      var card = (await f.c.read(myCardsProvider.future)).single;
      expect(card.balance, 1000.0);
      await f.c
          .read(ingestPipelineProvider)!
          .ingest(
            IngestInput(
              channel: TxnSource.sms,
              sender: 'ENBD',
              rawText: 'Purchase of AED 45.00 with Credit Card ending 1234 at CARREFOUR, DUBAI.',
              receivedAt: dubai(2026, 12, 2, 10),
            ),
          );
      f.c.invalidate(myCardsProvider);
      f.refresh();
      card = (await f.c.read(myCardsProvider.future)).single;
      expect(card.balance, 1045.0);
      expect(card.dueDate, DateTime(2026, 12, 5));
    },
  );

  // Card dues count towards safe-to-spend only up to the next payday.
  for (final (payday, now, due) in [
    (25, dubai(2026, 12, 2, 9), 1000.0), // 5 Dec is before 25 Dec
    (
      25,
      dubai(2026, 12, 20, 9),
      0.0,
    ), // next due 5 Jan, after the 24 Dec cycle end
    (1, dubai(2026, 12, 6, 9), 0.0), // next due 5 Jan, after 31 Dec
    (1, dubai(2026, 12, 2, 9), 1000.0),
    (31, dubai(2027, 2, 3, 9), 1000.0), // cycle 31 Jan - 27 Feb holds 5 Feb
  ]) {
    test(
      'payday $payday on ${now.toIso8601String()}: card dues counted AED $due',
      () async {
        final f = await _withCard(now, payday);
        final safe = await f.repo.safeToSpend();
        expect(safe.cardDues, due);
      },
    );
  }

  test('card usage "this month" is the pay cycle, USD converted', () async {
    final f = await _withCard(dubai(2026, 12, 2, 9), 25);
    final card = (await f.c.read(myCardsProvider.future)).single;
    final pipe = f.c.read(ingestPipelineProvider)!;
    Future<void> sms(String body, DateTime at) => pipe.ingest(
      IngestInput(
        channel: TxnSource.sms,
        sender: 'ENBD',
        rawText: body,
        receivedAt: at,
      ),
    );
    await sms(
      'Purchase of AED 100.00 with Credit Card ending 1234 at CARREFOUR, DUBAI.',
      dubai(2026, 11, 28, 12),
    );
    await sms(
      'Purchase of AED 50.00 with Credit Card ending 1234 at SPINNEYS, DUBAI.',
      dubai(2026, 12, 2, 10),
    );
    await sms(
      'Purchase of AED 30.00 with Credit Card ending 1234 at NOON, DUBAI.',
      dubai(2026, 11, 20, 12),
    );
    await sms(
      'Purchase of USD 20.00 with Credit Card ending 1234 at AMAZON.COM.',
      dubai(2026, 12, 2, 11),
    );
    f.refresh();
    final txs = await f.c.read(transactionsProvider.future);
    final cycle = cardStandings([card], txs, now: f.now, payday: 25).single;
    expect(
      cycle.spend,
      closeTo(223.45, 0.01),
      reason:
          '28 Nov, 2 Dec and USD 20 (about AED 73.45) are in the 25 Nov cycle',
    );
    final calendar = cardStandings([card], txs, now: f.now).single;
    expect(
      calendar.spend,
      closeTo(123.45, 0.01),
      reason: 'payday 1: December only',
    );
  });
}
