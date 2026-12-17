import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/engine/goals.dart' show GoalKind;
import 'package:pulse/data/goal_models.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/round_ups.dart';

import 'flow_harness.dart';

Transaction _tx(
  String id,
  double amount, {
  String card = 'card1',
  bool income = false,
  bool refund = false,
  bool hold = false,
  bool excluded = false,
  String? transfer,
  String currency = 'AED',
}) => Transaction(
  id: id,
  merchant: 'Shop',
  amount: amount,
  category: SpendCategory.groceries,
  date: dubai(2026, 12, 5),
  source: TxSource.sms,
  cardId: card,
  accountLabel: 'Card',
  isIncome: income,
  refund: refund,
  pendingHold: hold,
  excluded: excluded,
  transferKind: transfer,
  currency: currency,
);

/// Round-ups are a tally, never a transfer: card payments rounded up add to
/// the chosen goal's suggestion, and only "I moved it" records a
/// contribution.
void main() {
  test('only card spending and card refunds in AED are rounded up', () {
    final lines = roundUpLines(
      [
        _tx('spend', 23.40),
        _tx('cash', 23.40, card: 'cash'),
        _tx('hold', 23.40, hold: true),
        _tx('bill', 500, transfer: 'card_bill'),
        _tx('hidden', 23.40, excluded: true),
        _tx('usd', 23.40, currency: 'USD'),
        _tx('salary', 15000, income: true),
        _tx('refund', 23.40, income: true, refund: true),
      ],
      {'card1'},
    );
    expect([for (final l in lines) l.id], ['spend', 'refund']);
    expect(lines.first.amountMinor, 2340);
    expect(lines.last.refund, isTrue);
  });

  test('off by default: nothing is tallied', () async {
    final f = await Flow.open(
      now: dubai(2026, 12, 10, 9),
      payday: 1,
      overrides: [kvStoreProvider.overrideWithValue(MemoryKvStore())],
    );
    expect(await f.c.read(roundUpViewProvider.future), isNull);
  });

  test('card payments tally to the goal; I moved it records it once', () async {
    final kv = MemoryKvStore();
    final f = await Flow.open(
      now: dubai(2026, 12, 10, 9),
      payday: 1,
      overrides: [kvStoreProvider.overrideWithValue(kv)],
    );
    final card = await f.repo.addCard(
      catalogId: 'enbd-skywards-infinite',
      last4: '4821',
      limit: 20000,
    );
    for (final (m, a, d) in [
      ('Carrefour', 23.40, 2),
      ('ENOC', 118.75, 4),
      ('Talabat', 40.00, 6), // already on a step: adds nothing
      ('Old month', 12.30, -5), // November: not this month
    ]) {
      await f.repo.addManualTransaction(
        merchant: m,
        amount: a,
        category: await f.category('groceries'),
        date: d > 0 ? dubai(2026, 12, d) : dubai(2026, 11, 30 + d),
        accountId: card.id,
      );
    }
    // Cash is not a card payment.
    await f.repo.addManualTransaction(
      merchant: 'Cafe',
      amount: 7.50,
      category: await f.category('dining'),
      date: dubai(2026, 12, 7),
    );
    final goals = f.c.read(goalServiceProvider);
    await goals.save(
      GoalRecord(
        id: 'g1',
        name: 'Emergency fund',
        kind: GoalKind.save,
        targetMinor: 2000000,
        createdAt: dubai(2026, 10, 1),
      ),
    );
    final prefs = f.c.read(roundUpPrefsProvider.notifier);
    await f.c.read(roundUpPrefsProvider.future);
    await prefs.setEnabled(true);
    await prefs.setGoal('g1');
    f.refresh();
    final v = (await f.c.read(roundUpViewProvider.future))!;
    // 23.40 -> 25 (1.60) + 118.75 -> 120 (1.25) = AED 2.85.
    expect(v.tally.tallyMinor, 285);
    expect(v.tally.payments, 2);
    expect(v.goal?.id, 'g1');
    expect(v.monthKey, '2026-12-01');
    // Nothing moved by Pulse: the goal is untouched until the person says so.
    expect((await goals.view('g1'))!.state.currentMinor, 0);

    await goals.contribute('g1', v.tally.toMoveMinor, note: 'Round-ups');
    await prefs.addMoved(v.monthKey, v.tally.toMoveMinor);
    f.c.invalidate(goalsProvider);
    f.c.invalidate(roundUpViewProvider);
    final after = (await f.c.read(roundUpViewProvider.future))!;
    expect(after.tally.toMoveMinor, 0);
    expect((await goals.view('g1'))!.state.currentMinor, 285);
    // The choice is kept on the phone, and backed up with the other prefs.
    expect(kv.data[roundUpPrefsKey], contains('"enabled":true'));

    // A cap and a bigger step change the suggestion, not what was moved.
    await prefs.setStep(1000);
    await prefs.setCap(300);
    f.c.invalidate(roundUpViewProvider);
    final capped = (await f.c.read(roundUpViewProvider.future))!;
    // 23.40 -> 30 (6.60) + 118.75 -> 120 (1.25) + 40 exact = 7.85, capped 3.
    expect(capped.tally.rawMinor, 785);
    expect(capped.tally.tallyMinor, 300);
    expect(capped.tally.capReached, isTrue);
    expect(capped.tally.toMoveMinor, 15);
  });
}
