import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/remittance.dart';
import 'package:pulse/core/engine/types.dart';

void main() {
  RemitHit? run(
    String merchant, {
    String? text,
    Direction d = Direction.debit,
    int? amount,
  }) => classifyRemittance(
    merchant: merchant,
    text: text,
    direction: d,
    amountMinor: amount,
  );

  group('classifyRemittance', () {
    test('known remittance services', () {
      expect(run('AL ANSARI EXCHANGE')?.provider.id, 'al_ansari');
      expect(run('ALANSARI')?.provider.id, 'al_ansari');
      expect(run('Wise')?.provider.id, 'wise');
      expect(run('WISE PAYMENTS LTD')?.provider.id, 'wise');
      expect(run('LULU EXCHANGE')?.provider.id, 'lulu');
      expect(run('Western Union')?.provider.id, 'western_union');
      expect(run('Remitly')?.provider.id, 'remitly');
    });

    test('a bank overseas transfer has no named provider', () {
      final h = run(
        'Transfer',
        text: 'Outward remittance of AED 2,000 to beneficiary in India',
      );
      expect(h?.provider.id, 'bank');
    });

    test('ordinary spending is left alone', () {
      expect(run('LULU HYPERMARKET'), isNull);
      expect(run('WISE GUYS CAFE'), isNull);
      expect(run('CARREFOUR'), isNull);
      expect(run('Wise', d: Direction.credit), isNull);
      expect(
        classifyRemittance(
          merchant: 'WISE',
          text: null,
          direction: Direction.debit,
          currency: 'USD',
        ),
        isNull,
      );
    });

    test('reads what arrived and the fee from the message', () {
      final h = run(
        'AL ANSARI EXCHANGE',
        text: 'You sent AED 1,215.00 via Al Ansari. Beneficiary gets INR 27,500.00. Fee AED 15.00',
      );
      expect(h?.currency, 'INR');
      expect(h?.destMinor, 2750000);
      expect(h?.feeMinor, 1500);
    });

    test('amount after the code, and a rate when no amount is given', () {
      expect(
        run(
          'WISE',
          text: 'Sent AED 500, recipient receives 6,800 PHP',
        )?.destMinor,
        680000,
      );
      final h = run(
        'LULU EXCHANGE',
        text: 'Remittance to INR account. Rate 22.85 Fee AED 10',
        amount: 100000,
      );
      // (1000 - 10) AED at 22.85
      expect(h?.destMinor, 2262150);
    });
  });

  group('cost against the mid-market rate', () {
    RemitEntry entry({
      int aed = 121500,
      int? dest = 2750000,
      int? fee = 1500,
      double? mid = 0.0425,
    }) => RemitEntry(
      id: 't',
      date: DateTime.utc(2026, 11, 20),
      aedMinor: aed,
      providerId: 'al_ansari',
      currency: 'INR',
      destMinor: dest,
      feeMinor: fee,
      midAedPerUnit: mid,
    );

    test('splits the cost into the stated fee and the rate margin', () {
      // 27,500 INR is worth 1,168.75 AED at 0.0425. Paid 1,215.
      final k = entry().cost!;
      expect(k.totalMinor, 4625);
      expect(k.feeMinor, 1500);
      expect(k.spreadMinor, 3125);
      expect(k.pct, closeTo(3.81, 0.01));
      expect(k.midRate, closeTo(23.53, 0.01));
      expect(k.effectiveRate, closeTo(22.63, 0.01));
    });

    test('no mid-market rate saved means no verdict, not a guess', () {
      expect(entry(mid: null).cost, isNull);
      expect(entry(dest: null).cost, isNull);
      expect(entry(mid: null).effectiveRate, closeTo(22.63, 0.01));
    });

    test('a fee larger than the whole cost is capped', () {
      final k = entry(fee: 99999).cost!;
      expect(k.feeMinor, k.totalMinor);
      expect(k.spreadMinor, 0);
    });
  });

  group('summarise', () {
    final entries = [
      RemitEntry(
        id: 'a',
        date: DateTime.utc(2026, 1, 5),
        aedMinor: 100000,
        providerId: 'wise',
        currency: 'INR',
        destMinor: 2300000,
        midAedPerUnit: 0.0435,
      ),
      RemitEntry(
        id: 'b',
        date: DateTime.utc(2026, 3, 9),
        aedMinor: 200000,
        providerId: 'al_ansari',
        currency: 'INR',
        destMinor: 4500000,
        feeMinor: 2000,
        midAedPerUnit: 0.0435,
      ),
      RemitEntry(
        id: 'c',
        date: DateTime.utc(2026, 3, 20),
        aedMinor: 50000,
        providerId: 'wise',
        currency: 'PHP',
      ),
      RemitEntry(
        id: 'd',
        date: DateTime.utc(2025, 12, 1),
        aedMinor: 70000,
        providerId: 'wise',
      ),
    ];

    test('totals for one year by country, provider and month', () {
      final s = summarise(entries, 2026);
      expect(s.totalMinor, 350000);
      expect(s.count, 3);
      expect(s.byCountry.map((g) => g.key), ['INR', 'PHP']);
      expect(s.byCountry.first.aedMinor, 300000);
      expect(s.byProvider.first.key, 'al_ansari');
      expect(s.byMonth[0], 100000);
      expect(s.byMonth[2], 250000);
      expect(remitYears(entries), [2026, 2025]);
    });

    test('only comparable transfers feed the average cost', () {
      final s = summarise(entries, 2026);
      // a: 23000 INR = 1000.50 AED, paid 1000 -> better than mid (cost -0.5)
      // b: 45000 INR = 1957.50 AED, paid 2000 -> cost 42.50
      expect(s.analysedMinor, 300000);
      expect(s.providerCost.first.providerId, 'wise');
      expect(s.avgCostPct, isNotNull);
      expect(s.providerCost.length, 2);
    });
  });
}
