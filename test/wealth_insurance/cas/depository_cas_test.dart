import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';

/// NSDL / CDSL CAS parsing (#555) on SYNTHETIC samples that follow the
/// public layout. A real statement is still needed to confirm the columns.
void main() {
  DepositoryCas load(String f) => parseDepositoryCas(
    File('test/fixtures/depository_cas/$f').readAsStringSync(),
  );

  DepositoryHolding byIsin(DepositoryCas c, String isin) =>
      c.holdings.singleWhere((h) => h.isin == isin);

  group('NSDL sample', () {
    final cas = load('nsdl_synthetic.txt');

    test('statement facts', () {
      expect(cas.depository, Depository.nsdl);
      expect(cas.statementDate, const CalDate(2026, 11, 30));
      expect(cas.warnings, isEmpty);
      expect(cas.skippedEquities, 1);
      // The demat fund (M) and the folio held outside it (F): both are
      // funds the import skips (#696).
      expect(cas.skippedFunds, 2);
      expect(cas.holdings.map((h) => h.isin), [
        'INE000B07AB1',
        'INE111C08CD2',
        'IN0020230085',
        'IN0020170026',
      ]);
    });

    test('NCD held in two demat accounts is one holding', () {
      final h = byIsin(cas, 'INE000B07AB1');
      expect(h.security, DebtSecurity.corporateBond);
      expect(h.name, 'EXAMPLE FINANCE LIMITED SR I 9.25 NCD');
      expect(h.units, 45);
      expect(h.couponBps, 925);
      expect(h.maturesOn, const CalDate(2027, 3, 15));
      expect(h.faceValueMinor, 100000);
      expect(h.marketPriceMinor, 101240);
      expect(h.valueMinor, 4555800);
    });

    test('wrapped bond name is joined', () {
      final h = byIsin(cas, 'INE111C08CD2');
      expect(h.name, 'SAMPLE HOUSING FINANCE LTD TAX FREE BOND SERIES 2A');
      expect(h.units, 40);
      expect(h.couponBps, 735);
      expect(h.maturesOn, const CalDate(2031, 1, 22));
      expect(h.valueMinor, 4420000);
    });

    test('government security and gold bond', () {
      final g = byIsin(cas, 'IN0020230085');
      expect(g.security, DebtSecurity.government);
      expect(g.couponBps, 718);
      expect(g.maturesOn, const CalDate(2033, 8, 14));
      expect(g.faceValueMinor, 10000);
      expect(g.units, 500);
      expect(g.valueMinor, 5062500);
      final s = byIsin(cas, 'IN0020170026');
      expect(s.security, DebtSecurity.goldBond);
      expect(s.couponBps, 250);
      expect(s.maturesOn, const CalDate(2033, 9, 8));
      expect(s.faceValueMinor, 592600);
      expect(s.units, 10);
      expect(s.marketPriceMinor, 889800);
      expect(s.valueMinor, 8898000);
      final m = bondMetaFromHolding(s)!;
      expect(m.type, BondType.goldLinked);
      expect(m.gramsPerUnit, 1);
      expect(m.couponsPerYear, 2);
    });
  });

  group('CDSL sample', () {
    final cas = load('cdsl_synthetic.txt');

    test('statement facts', () {
      expect(cas.depository, Depository.cdsl);
      expect(cas.statementDate, const CalDate(2026, 11, 30));
      expect(cas.warnings, isEmpty);
      expect(cas.skippedEquities, 1);
      // The demat fund and the one under "Mutual fund units held" (SOA
      // form): both are funds the import skips (#696).
      expect(cas.skippedFunds, 2);
      expect(cas.holdings.map((h) => h.isin), [
        'INE222D07EF3',
        'IN0020190362',
        'IN002026X123',
        'INE333E08GH4',
      ]);
    });

    test('NCD with coupon, maturity and face value in its name', () {
      final h = byIsin(cas, 'INE222D07EF3');
      expect(h.security, DebtSecurity.corporateBond);
      expect(
        h.name,
        'DEMO CAPITAL LIMITED SEC RED NCD 10.50% 30JUN2028 FV RS 1000',
      );
      expect(h.units, 15);
      expect(h.couponBps, 1050);
      expect(h.maturesOn, const CalDate(2028, 6, 30));
      expect(h.faceValueMinor, 100000);
      expect(h.marketPriceMinor, 102000);
      expect(h.valueMinor, 1530000);
    });

    test('gold bond maturity estimated from its series year', () {
      final h = byIsin(cas, 'IN0020190362');
      expect(h.security, DebtSecurity.goldBond);
      expect(h.units, 25);
      expect(h.couponBps, 250);
      expect(h.maturesOn, isNull);
      expect(h.maturityYear, 2027);
      expect(h.valueMinor, 22125000);
      final m = bondMetaFromHolding(h)!;
      expect(m.type, BondType.goldLinked);
      expect(m.gramsPerUnit, 1);
      expect(m.maturesOn, const CalDate(2027, 12, 31));
      expect(m.faceValueMinor, 885000);
    });

    test('T-bill and perpetual bond', () {
      final t = byIsin(cas, 'IN002026X123');
      expect(t.security, DebtSecurity.government);
      expect(t.couponBps, 0);
      expect(t.maturesOn, const CalDate(2027, 9, 17));
      expect(t.faceValueMinor, 10000);
      expect(t.units, 100);
      expect(t.valueMinor, 964000);
      expect(bondMetaFromHolding(t)!.couponsPerYear, 0);
      final p = byIsin(cas, 'INE333E08GH4');
      expect(p.perpetual, isTrue);
      expect(p.couponBps, 810);
      expect(p.units, 5);
      expect(p.valueMinor, 5025000);
      expect(bondMetaFromHolding(p)!.maturesOn, perpetualMaturity);
    });
  });

  group('NSDL sample with a page break inside a table', () {
    final cas = load('nsdl_pagebreak_synthetic.txt');

    test('rows on both pages and the gold bond section are read', () {
      expect(cas.statementDate, const CalDate(2026, 12, 31));
      expect(cas.warnings, isEmpty);
      expect(cas.holdings.map((h) => h.isin), [
        'INE000B07AB1',
        'INE444F07IJ5',
        'INE555G07KL6',
        'IN0020220110',
      ]);
      final z = byIsin(cas, 'INE444F07IJ5');
      expect(z.name, 'EXAMPLE NBFC LIMITED ZERO COUPON BOND');
      expect(z.couponBps, 0);
      expect(z.maturesOn, isNull);
      expect(z.faceValueMinor, 10000000);
      expect(z.units, 2);
      expect(z.valueMinor, 17700000);
      final n = byIsin(cas, 'INE555G07KL6');
      expect(n.couponBps, 875);
      expect(n.maturesOn, const CalDate(2029, 10, 5));
      expect(n.units, 100);
      expect(n.marketPriceMinor, 99850);
      final g = byIsin(cas, 'IN0020220110');
      expect(g.security, DebtSecurity.goldBond);
      expect(g.maturesOn, const CalDate(2031, 1, 10));
      expect(g.units, 4);
      expect(g.valueMinor, 3648000);
    });

    test('a bond with no maturity at all is left out of the import', () {
      final plan = planDepositoryImport(cas.holdings, const []);
      expect(plan.unusable, ['INE444F07IJ5']);
      expect(plan.creates, 3);
    });
  });

  test('text that is not a depository CAS gives no holdings', () {
    final cas = parseDepositoryCas(
      'Consolidated Account Statement\nFolio No: 1 PAN: X\nExample Fund',
    );
    expect(cas.holdings, isEmpty);
  });

  group('import by ISIN', () {
    // A tiny in-memory stand-in for HoldingStore.
    List<ManualHolding> apply(
      List<ManualHolding> store,
      DepositoryImportPlan plan,
    ) {
      final out = [...store];
      for (final u in plan.upserts) {
        final h = ManualHolding(
          id: u.existingId ?? 'bond-${out.length + 1}',
          kind: BondMeta.kind,
          name: u.name,
          currency: 'INR',
          valueMinor: u.valueMinor,
          meta: u.meta.toJson(),
        );
        final i = out.indexWhere((e) => e.id == u.existingId);
        if (i >= 0) {
          out[i] = h;
        } else {
          out.add(h);
        }
      }
      return out;
    }

    test('re-importing the same statements adds nothing', () {
      final both = [
        ...load('nsdl_synthetic.txt').holdings,
        ...load('cdsl_synthetic.txt').holdings,
      ];
      final first = planDepositoryImport(both, const []);
      expect(first.creates, 8);
      expect(first.unusable, isEmpty);
      final store = apply(const [], first);
      expect(store, hasLength(8));

      final again = planDepositoryImport(both, store);
      expect(again.creates, 0);
      expect(again.updates, 8);
      final after = apply(store, again);
      expect(after, hasLength(8));
      expect(after.map((h) => h.bond!.isin).toSet(), hasLength(8));
    });

    test('an update keeps what the user typed and refreshes the units', () {
      final mine = ManualHolding(
        id: 'mine',
        kind: BondMeta.kind,
        name: 'My NCD',
        currency: 'INR',
        meta: BondMeta(
          issuer: 'Example Finance',
          isin: 'ine000b07ab1',
          faceValueMinor: 100000,
          units: 10,
          couponRateBps: 925,
          couponsPerYear: 4,
          maturesOn: const CalDate(2027, 3, 15),
          purchasePriceMinor: 99000,
          purchasedOn: const CalDate(2024, 1, 2),
        ).toJson(),
      );
      final plan = planDepositoryImport(load('nsdl_synthetic.txt').holdings, [
        mine,
      ]);
      final u = plan.upserts.singleWhere((u) => u.existingId == 'mine');
      expect(u.name, 'My NCD');
      expect(u.meta.units, 45);
      expect(u.meta.marketPriceMinor, 101240);
      expect(u.meta.purchasePriceMinor, 99000);
      expect(u.meta.purchasedOn, const CalDate(2024, 1, 2));
      expect(u.meta.couponsPerYear, 4);
      expect(u.meta.issuer, 'Example Finance');
      expect(u.valueMinor, 4555800);
      expect(plan.creates, 3);
      expect(plan.notInStatement, isEmpty);
    });

    test('a held bond missing from the statement is reported, not removed', () {
      final old = ManualHolding(
        id: 'old',
        kind: BondMeta.kind,
        name: 'Sold bond',
        meta: BondMeta(
          isin: 'INE999Z07ZZ9',
          faceValueMinor: 100000,
          units: 1,
          couponRateBps: 800,
          maturesOn: const CalDate(2030, 1, 1),
        ).toJson(),
      );
      final plan = planDepositoryImport(load('cdsl_synthetic.txt').holdings, [
        old,
      ]);
      expect(plan.notInStatement, ['old']);
      expect(plan.creates, 4);
    });
  });
}
