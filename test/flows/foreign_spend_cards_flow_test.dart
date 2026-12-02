import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/cap_snapshot.dart';
import 'package:pulse/data/providers.dart';

import 'flow_harness.dart';

/// A purchase abroad is card spend like any other. The budget already counted
/// it in AED, but the card engines (cashback caps, card spend this cycle,
/// "Which card", fee-waiver progress, monthly review) read the ledger with an
/// AED-only filter, so a USD 20 purchase vanished from the card's numbers.
void main() {
  for (final payday in [1, 25]) {
    test(
      'USD purchase counts toward the card cycle and cap (payday $payday)',
      () async {
        final f = await Flow.open(
          now: dubai(2026, 12, 2, 9),
          payday: payday,
          seed: (f) async {
            await f.repo.addCard(
              catalogId: 'enbd-skywards-infinite',
              last4: '1234',
              limit: 20000,
              statementDay: 12,
              dueDay: 5,
              owed: 0,
            );
          },
        );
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
          dubai(2026, 12, 1, 12),
        );
        await sms(
          'Purchase of USD 20.00 with Credit Card ending 1234 at AMAZON.COM.',
          dubai(2026, 12, 2, 8),
        );
        f.refresh();

        final snap = await (f.repo as CapSource).capSnapshot();
        final status = snap.cards.single;
        // AED 100 + USD 20 at the 3.6725 peg (AED 73.45).
        expect(status.spendAed, closeTo(173.45, 0.01), reason: 'cap tracker');
        expect(
          snap.history.fold<int>(0, (a, s) => a + s.amountMinor),
          17345,
          reason: 'forecast history',
        );

        // The card the person sees reads the same cycle.
        f.c.invalidate(myCardsProvider);
        final card = (await f.c.read(myCardsProvider.future)).single;
        final held = snap.held.single;
        expect(held.id, isNotEmpty);
        expect(card.last4, '1234');

        // Budget and card agree on what was spent.
        final txs = await f.c.read(transactionsProvider.future);
        final usd = txs.firstWhere(
          (t) => t.merchant.toUpperCase().contains('AMAZON'),
        );
        expect(usd.foreign?.currency, 'USD');
        expect(usd.amount, closeTo(73.45, 0.01));
      },
    );
  }

  test('monthly review counts a purchase abroad at its AED value', () async {
    final f = await Flow.open(
      now: dubai(2026, 12, 20, 9),
      payday: 1,
      seed: (f) async {
        await f.repo.addCard(
          catalogId: 'enbd-skywards-infinite',
          last4: '1234',
          limit: 20000,
          dueDay: 5,
          owed: 0,
        );
      },
    );
    final pipe = f.c.read(ingestPipelineProvider)!;
    await pipe.ingest(
      IngestInput(
        channel: TxnSource.sms,
        sender: 'ENBD',
        rawText: 'Purchase of USD 100.00 with Credit Card ending 1234 at AMAZON.COM.',
        receivedAt: dubai(2026, 12, 3, 12),
      ),
    );
    final review = await f.c.read(monthReviewProvider(f.today).future);
    // Earned is worked out from the AED value; before, the payment was
    // dropped and the card showed nothing for the month.
    expect(review.cards, isNotEmpty);
    expect(review.cards.single.spendMinor, 36725);
  });
}
