import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/cap_tracker.dart';
import 'package:pulse/core/engine/fee_tracker.dart';
import 'package:pulse/data/cap_snapshot.dart';
import 'package:pulse/data/fee_providers.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/providers.dart';

import '../../flows/flow_harness.dart';
import 'card_fixtures.dart';

/// #581: card engines run in the card's own billing currency. An Indian
/// card's cashback cap, fee waiver and card value are worked out and shown in
/// rupees; a UAE card's in dirhams, whatever the home currency is.
void main() {
  // Bundled rate: 1 INR = AED 0.0425, so AED 100 bills about ₹2,352.94.
  const aed100InPaise = 235294;

  Future<Flow> wallet({bool inrInCatalog = true}) => Flow.open(
    now: dubai(2026, 12, 20, 9),
    seed: (f) async {
      await insertInrCatalogCard(f.db, currencyInCatalog: inrInCatalog);
      await insertAedCatalogCard(f.db);
      // The Indian card's account keeps the AED default when the catalog
      // says INR (a card added from the catalog), else the account is INR.
      await insertOwnedCard(
        f.db,
        accountId: 'acct-in',
        catalogId: 'test-in-cashback',
        last4: '4321',
        currency: inrInCatalog ? 'AED' : 'INR',
      );
      await insertOwnedCard(
        f.db,
        accountId: 'acct-ae',
        catalogId: 'test-ae-cashback',
        last4: '8765',
      );
      // On the Indian card: ₹14,000 of groceries, and AED 100 of groceries
      // in Dubai, which the bank bills in rupees.
      await insertSpend(
        f.db,
        accountId: 'acct-in',
        minor: 1400000,
        currency: 'INR',
        at: dubai(2026, 12, 5),
      );
      await insertSpend(
        f.db,
        accountId: 'acct-in',
        minor: 10000,
        currency: 'AED',
        at: dubai(2026, 12, 6),
      );
      // On the UAE card: AED 6,000 of groceries and ₹1,000 spent in India.
      await insertSpend(
        f.db,
        accountId: 'acct-ae',
        minor: 600000,
        currency: 'AED',
        at: dubai(2026, 12, 7),
      );
      await insertSpend(
        f.db,
        accountId: 'acct-ae',
        minor: 100000,
        currency: 'INR',
        at: dubai(2026, 12, 8),
      );
    },
  );

  for (final inCatalog in [true, false]) {
    final from = inCatalog ? 'catalog' : 'account';
    test('an INR cashback cap counts rupee spend and converts AED spend '
        '(currency from the $from)', () async {
      final f = await wallet(inrInCatalog: inCatalog);
      final snap = await (f.repo as CapSource).capSnapshot();
      final inr = snap.cards.firstWhere((c) => c.cardId == 'acct-in');
      expect(inr.currency, 'INR');
      expect(inr.spendAed, closeTo((1400000 + aed100InPaise) / 100, 0.01));
      final m = inr.meters.single;
      expect(m.currency, 'INR');
      expect(m.capAed, 1000);
      expect(m.earnedAed, closeTo(700 + aed100InPaise / 100 * 0.05, 0.01));
      expect(m.level, CapLevel.near);

      // The UAE card stays in AED: ₹1,000 counts at about AED 42.50.
      final aed = snap.cards.firstWhere((c) => c.cardId == 'acct-ae');
      expect(aed.currency, 'AED');
      expect(aed.spendAed, closeTo(6000 + 42.5, 0.01));
      expect(aed.meters.single.capAed, 300);
      expect(aed.meters.single.earnedAed, closeTo(240 + 42.5 * 0.04, 0.01));

      // Alerts name each card's own currency.
      final alerts = capAlerts(snap.cards);
      final inAlert = alerts.firstWhere((a) => a.cardId == 'acct-in');
      expect(inAlert.message, contains('₹817.65 of 1,000'));
      final aeAlert = alerts.firstWhere((a) => a.cardId == 'acct-ae');
      expect(aeAlert.message, contains('AED 241.70 of 300'));
    });
  }

  test('the fee tracker and card value run in rupees for the Indian card, '
      'in dirhams for the UAE card', () async {
    final f = await wallet();
    final report = await f.c.read(cardValueProvider.future);
    final inr = report.extras['acct-in']!;
    expect(inr.currency, 'INR');
    expect(inr.feeRule!.currency, 'INR');
    expect(inr.feeRule!.feeMinor, 50000);
    expect(
      inr.feeSpends.fold<int>(0, (a, s) => a + s.amountMinor),
      1400000 + aed100InPaise,
    );
    final aed = report.extras['acct-ae']!;
    expect(aed.currency, 'AED');
    expect(aed.feeRule!.currency, 'AED');
    expect(
      aed.feeSpends.fold<int>(0, (a, s) => a + s.amountMinor),
      600000 + 4250,
    );

    await f.c.read(feePrefsProvider.future);
    await f.c
        .read(feePrefsProvider.notifier)
        .setFeeDate('acct-in', f.today.addDays(30));
    final fees = await f.c.read(cardFeesProvider.future);
    final fee = fees.firstWhere((x) => x.accountId == 'acct-in');
    expect(fee.outlook.remainingMinor, 20000000 - 1400000 - aed100InPaise);
    final nudge = feeNudge(
      cardKey: fee.accountId,
      cardTitle: fee.title,
      o: fee.outlook,
    )!;
    expect(nudge.body, contains('₹1,83,647 more spend'));
    expect(nudge.body, contains('the ₹500 fee'));
    expect(nudge.body, isNot(contains('AED')));
  });

  test('missed cashback and the monthly review compare cards billed in one '
      'currency only', () async {
    final f = await wallet();
    final repo = f.repo as LocalPulseRepository;
    // One earning card per currency: nothing to compare against.
    final missed = await repo.foundMissed(f.today.addDays(-30), f.today);
    expect(missed.show, isFalse);

    final review = await f.c.read(monthReviewProvider(f.today).future);
    // AED wins the tie; the Indian card is left out, not added in dirhams.
    expect(review.currency, 'AED');
    expect(review.cards.map((c) => c.id), ['acct-ae']);
    expect(review.cards.single.spendMinor, 600000 + 4250);
  });

  test(
    'with two Indian cards, missed cashback is worked out in rupees',
    () async {
      final f = await wallet();
      await insertInrCatalogCard(
        f.db,
        id: 'test-in-better',
        groceriesRate: 0.1,
      );
      await insertOwnedCard(
        f.db,
        accountId: 'acct-in2',
        catalogId: 'test-in-better',
        last4: '1111',
      );
      final repo = f.repo as LocalPulseRepository;
      final missed = await repo.foundMissed(f.today.addDays(-30), f.today);
      expect(missed.currency, 'INR');
      expect(missed.show, isTrue);
      // In rupees: ₹14,000 at 10% stops at the better card's ₹1,000 cap
      // (₹300 more than the ₹700 earned); the AED 100 payment, billed about
      // ₹2,352.94, earns ₹117.64 more. In dirhams it would be about AED 17.
      expect(missed.totalMinor, closeTo(30000 + 11764, 2));
    },
  );

  test('an AED-only wallet is unchanged', () async {
    final f = await Flow.open(
      now: dubai(2026, 12, 20, 9),
      seed: (f) async {
        await insertAedCatalogCard(f.db);
        await insertOwnedCard(
          f.db,
          accountId: 'acct-ae',
          catalogId: 'test-ae-cashback',
          last4: '8765',
        );
        await insertSpend(
          f.db,
          accountId: 'acct-ae',
          minor: 700000,
          currency: 'AED',
          at: dubai(2026, 12, 7),
        );
      },
    );
    final snap = await (f.repo as CapSource).capSnapshot();
    final s = snap.cards.single;
    expect(s.currency, 'AED');
    expect(s.meters.single.earnedAed, 280);
    expect(
      capAlerts(snap.cards).single.message,
      'Sample Bank UAE Dirham Cashback is nearly at its cap: '
      'AED 280 of 300 this month',
    );
    expect(
      (await f.c.read(cardValueProvider.future)).extras.values.single.currency,
      'AED',
    );
  });
}
