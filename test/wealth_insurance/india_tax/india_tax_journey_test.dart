import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/india_tax.dart';
import 'package:pulse/core/widgets/widgets.dart' show Pill;
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/insurance/premium_providers.dart';
import 'package:pulse/features/insurance/tax_providers.dart';
import 'package:pulse/features/insurance/tax_summary_screen.dart';
import 'package:pulse/features/wealth/retirement_providers.dart';

import '../../qa/harness.dart' show qaGuard, shutDown;
import '../journeys/journey_kit.dart';

/// The India tax summary end to end through the real app (#553): a rupee
/// health policy added in the policy sheet, a rupee life policy with a
/// payment linked from the ledger, and a PPF account with a yearly amount;
/// then who the health cover is for, an item added by hand, leave out,
/// another year and the shared list. Also: never shown to an AED-only
/// user, and readable at twice the text size in the dark.
void main() {
  Future<void> run(
    WidgetTester tester,
    Future<void> Function(Journey j, List<String> shared) body, {
    bool dark = false,
    double textScale = 1,
  }) async {
    final shared = <String>[];
    final j = await Journey.open(
      tester,
      dark: dark,
      textScale: textScale,
      overrides: [
        indiaTaxShareProvider.overrideWithValue((t) async => shared.add(t)),
      ],
    );
    await qaGuard(j.app, () async {
      await body(j, shared);
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  }

  ProviderContainer c(Journey j) => j.app.container;

  /// Pumps, with real time passing for the database, until [ready] holds.
  /// A provider started by a widget runs in the test's fake time, so it is
  /// never awaited from real time (that would hang); the frames move it.
  Future<void> until(
    Journey j,
    bool Function() ready, {
    String why = 'condition',
  }) async {
    for (var i = 0; i < 80; i++) {
      if (ready()) return;
      await j.app.real(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await j.settle(2);
    }
    fail('timed out waiting for $why');
  }

  /// Waits for a provider value to settle (loaded and not refreshing).
  Future<T> value<T>(Journey j, ProviderListenable<AsyncValue<T>> p) async {
    late AsyncValue<T> v;
    final sub = c(j).listen(p, (_, n) => v = n, fireImmediately: true);
    try {
      await until(j, () => v.hasValue && !v.isLoading, why: '$p');
      return v.requireValue;
    } finally {
      sub.close();
    }
  }

  /// Waits for the tax summary of [year] to load from the real stores.
  Future<IndiaTaxSummary> load(Journey j, [int year = 2026]) async {
    final s = await value(j, indiaTaxSummaryProvider(year));
    await j.settle();
    return s;
  }

  String total(TaxSection s) {
    final w = find.byKey(Key('tax-total-${s.name}'));
    expect(w, findsOneWidget, reason: 'no total for $s');
    return (w.evaluate().single.widget as Text).data!;
  }

  Future<InsurancePolicy> seedPolicy(Journey j, InsurancePolicy p) async {
    final saved = await j.app.real(
      () => c(j).read(insuranceServiceProvider).savePolicy(p),
    );
    c(j).invalidate(policiesProvider);
    return saved;
  }

  Future<void> seedPpf(Journey j, int yearlyRupees) async {
    await j.app.real(
      () => c(j)
          .read(holdingStoreProvider)
          .saveHolding(
            ManualHolding(
              id: '',
              kind: RetirementMeta.kind,
              name: '',
              currency: 'INR',
              valueMinor: 30000000,
              meta: RetirementMeta(
                scheme: RetirementScheme.ppf,
                balanceMinor: 30000000,
                balanceOn: journeyToday,
                yearlyContributionMinor: yearlyRupees * 100,
              ).toJson(),
            ),
          ),
    );
    // Saved straight to the store, so the lists are told, as the sheet does.
    c(j)
      ..invalidate(retirementHoldingsProvider)
      ..invalidate(assetsProvider)
      ..invalidate(netWorthProvider);
  }

  Future<void> openFromInsurance(Journey j) async {
    await j.app.go('/insurance');
    expect(await value(j, indiaTaxRelevantProvider), isTrue);
    await j.settle();
    await j.tapKey('india-tax-entry');
    expect(find.byType(TaxSummaryScreen), findsOneWidget);
    await load(j);
  }

  testWidgets('rupee health, life and PPF add up in the tax summary', (
    tester,
  ) async {
    await run(tester, (j, shared) async {
      // Nothing Indian yet: the entry is not on the Insurance screen.
      await j.app.go('/insurance');
      expect(await value(j, indiaTaxRelevantProvider), isFalse);
      await j.settle();
      expect(find.byKey(const Key('india-tax-entry')), findsNothing);

      // A health policy in rupees, through the real sheet.
      await j.addFromWealth('policy');
      await j.tap(find.widgetWithText(Pill, PolicyKind.health.label));
      await j.type('policy-insurer', 'Sample Health');
      await j.tapKey('policy-date');
      await j.pickDate(const CalDate(2027, 2, 1));
      await j.tapKey('policy-more');
      await j.tap(find.widgetWithText(Pill, 'INR'));
      await j.type('policy-premium', '18000');
      await j.tapKey('policy-save');
      final health = (await j.app.real(
        () => c(j).read(insuranceStoreProvider).policies(),
      )).single;
      expect(health.currency, 'INR');
      expect(health.premiumMinor, 1800000);

      // A life policy in rupees renewing 10 Dec, and a PPF account.
      final life = await seedPolicy(
        j,
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.lifeTerm,
          insurer: 'Example Life',
          currency: 'INR',
          premiumMinor: 4000000,
          sumInsuredMinor: 100000000,
          startOn: CalDate(2020, 12, 10),
          renewsOn: CalDate(2027, 12, 10),
        ),
      );
      await seedPpf(j, 60000);

      await openFromInsurance(j);
      expect(find.text('FY 2026-27'), findsOneWidget);
      expect(find.text(indiaTaxOldRegimeNote), findsOneWidget);
      expect(find.textContaining(indiaTaxNotAdviceNote), findsOneWidget);
      // 40,000 life (expected, nothing linked) + 60,000 PPF.
      expect(
        total(TaxSection.c80),
        '${inr(10000000)} of ${inr(15000000)} may count',
      );
      expect(
        total(TaxSection.d80Self),
        '${inr(1800000)} of ${inr(2500000)} may count',
      );
      expect(
        total(TaxSection.d80Parents),
        '${inr(0)} of ${inr(2500000)} may count',
      );
      expect(find.byKey(const Key('tax-section-ccd1b')), findsNothing);
      final lifeRow = find.byKey(Key('tax-line-policy:${life.id}'));
      expect(
        find.descendant(of: lifeRow, matching: find.textContaining('Expected')),
        findsOneWidget,
      );

      // The health cover is for the parents.
      await j.tapKey('tax-line-policy:${health.id}');
      await j.tapKey('tax-for-parents');
      await load(j);
      expect(
        total(TaxSection.d80Self),
        '${inr(0)} of ${inr(2500000)} may count',
      );
      expect(
        total(TaxSection.d80Parents),
        '${inr(1800000)} of ${inr(2500000)} may count',
      );
      final raw = await j.app.real(
        () =>
            c(j).read(kvStoreProvider).read(IndiaTaxPrefsController.storageKey),
      );
      expect(
        IndiaTaxPrefs.fromJson(jsonDecode(raw!)).healthFor[health.id],
        HealthFor.parents,
      );

      // A senior parent raises their limit.
      await j.tapKey('tax-senior-d80Parents');
      await load(j);
      expect(
        total(TaxSection.d80Parents),
        '${inr(1800000)} of ${inr(5000000)} may count',
      );

      // School fees by hand: 80C passes its limit.
      await j.tapKey('tax-add');
      expect(find.text('Add an item'), findsWidgets);
      await j.type('tax-item-amount', '70000');
      await j.type('tax-item-label', 'School fees');
      await j.tapKey('tax-item-save');
      await load(j);
      expect(
        total(TaxSection.c80),
        '${inr(15000000)} of ${inr(15000000)} may count',
      );
      expect(
        find.text('${inr(17000000)} entered, above the limit'),
        findsOneWidget,
      );
      expect(find.text('School fees'), findsOneWidget);

      // A payment from the ledger, in dirhams, linked to the life policy.
      final book = await value(j, priceBookProvider);
      final txId = await j.app.real(() async {
        final repo = c(j).read(repositoryProvider);
        final cats = await repo.categories();
        final t = await repo.addManualTransaction(
          amount: 1760,
          merchant: 'EXAMPLE LIFE',
          category: cats.firstWhere((x) => !x.isIncome && !x.isTransfer),
          date: DateTime(2026, 12, 9, 12),
        );
        return t.id;
      });
      final svc = await value(j, premiumServiceProvider);
      await j.app.real(() => svc.confirmLink(life.id, txId));
      c(j)
        ..invalidate(policiesProvider)
        ..invalidate(transactionsProvider);
      final s = await load(j);
      final aedRate = book.fx('AED') ?? 1.0;
      final inrRate = book.fx('INR')!;
      final paid = (176000 * aedRate / inrRate).round();
      final line = s
          .section(TaxSection.c80)
          .lines
          .firstWhere((l) => l.policyId == life.id);
      expect(line.source, TaxSource.paid);
      expect(line.amountMinor, paid);
      expect(
        find.descendant(
          of: find.byKey(Key('tax-line-policy:${life.id}')),
          matching: find.textContaining('Paid'),
        ),
        findsOneWidget,
      );

      // Leave the PPF account out: it stays listed, not added.
      final ppfLine = s
          .section(TaxSection.c80)
          .lines
          .firstWhere((l) => l.holdingId != null);
      await j.tapKey('tax-line-${ppfLine.key}');
      await j.tapKey('tax-leave-out');
      await load(j);
      expect(
        total(TaxSection.c80),
        '${inr(paid + 7000000)} of ${inr(15000000)} may count',
      );
      expect(find.textContaining('Left out'), findsOneWidget);

      // Shared as a list.
      await j.tapKey('tax-share');
      expect(shared, hasLength(1));
      expect(shared.single, startsWith('India tax summary, FY 2026-27'));
      expect(shared.single, contains(indiaTaxOldRegimeNote));
      expect(shared.single, contains('School fees: ${inr(7000000)}'));
      expect(shared.single, contains('left out'));
      expect(shared.single, contains('incometaxindia.gov.in'));

      // The year before: the hand-added item belongs to FY 2026-27 only.
      await j.scrollToTop();
      await j.tapKey('tax-fy-prev');
      await load(j, 2025);
      expect(find.text('FY 2025-26'), findsOneWidget);
      expect(find.text('School fees'), findsNothing);

      // Delete the hand-added item.
      await j.tapKey('tax-fy-next');
      await load(j);
      final item = (await load(j))
          .section(TaxSection.c80)
          .lines
          .firstWhere((l) => l.manualId != null);
      await j.tapKey('tax-line-${item.key}');
      await j.tapKey('tax-item-delete');
      await load(j);
      expect(find.text('School fees'), findsNothing);

      // Reachable from the Retirement section too.
      await j.openTile(AssetKind.retirement);
      await j.reveal(find.byKey(const Key('india-tax-entry')));
      expect(find.byKey(const Key('india-tax-entry')), findsOneWidget);
    });
  });

  testWidgets('an AED-only user never sees the tax view', (tester) async {
    await run(tester, (j, _) async {
      await seedPolicy(
        j,
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.health,
          insurer: 'Sample Health UAE',
          currency: 'AED',
          premiumMinor: 600000,
          renewsOn: CalDate(2027, 3, 1),
        ),
      );
      await j.app.go('/insurance');
      expect(await value(j, indiaTaxRelevantProvider), isFalse);
      await j.settle();
      expect(
        find.byKey(
          Key(
            'policy-row-${(await j.app.real(() => c(j).read(insuranceStoreProvider).policies())).single.id}',
          ),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('india-tax-entry')), findsNothing);
      expect(find.textContaining('80C'), findsNothing);
      await j.app.go('/wealth');
      expect(find.textContaining('India tax'), findsNothing);
    });
  });

  for (final dark in [false, true]) {
    testWidgets(
      'readable at twice the text size (${dark ? 'dark' : 'light'})',
      (tester) async {
        await run(tester, dark: dark, textScale: 2, (j, _) async {
          final p = await seedPolicy(
            j,
            const InsurancePolicy(
              id: '',
              kind: PolicyKind.health,
              insurer: 'Sample Health With A Long Insurer Name',
              planName: 'Family floater gold plus',
              currency: 'INR',
              premiumMinor: 3250000,
              renewsOn: CalDate(2027, 2, 1),
            ),
          );
          await seedPolicy(
            j,
            const InsurancePolicy(
              id: '',
              kind: PolicyKind.lifeSavings,
              insurer: 'Example Life',
              currency: 'INR',
              premiumMinor: 6000000,
              sumInsuredMinor: 50000000,
              startOn: CalDate(2018, 6, 1),
              maturesOn: CalDate(2038, 6, 1),
            ),
          );
          await seedPpf(j, 150000);
          await openFromInsurance(j);
          expect(find.textContaining('may count'), findsWidgets);
          await j.reveal(find.byKey(const Key('tax-limits-source')));
          expect(find.byKey(const Key('tax-limits-source')), findsOneWidget);
          await j.scrollToTop();
          await j.tapKey('tax-line-policy:${p.id}');
          expect(find.byKey(const Key('tax-for-parents')), findsOneWidget);
          await tester.tapAt(const Offset(10, 10));
          await j.settle(10);
          await j.tapKey('tax-add');
          expect(find.byKey(const Key('tax-item-save')), findsOneWidget);
        });
      },
    );
  }
}
