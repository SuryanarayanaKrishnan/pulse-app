import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/india_tax.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/core/widgets/widgets.dart' show Pill;
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/insurance/tax_providers.dart';
import 'package:pulse/features/insurance/tax_summary_screen.dart';

import '../../qa/harness.dart' show qaGuard, shutDown;
import '../journeys/journey_kit.dart';

/// #636 and #637 through the real app over a real (in-memory) database:
/// with home currency INR a new policy starts in rupees (so it counts in
/// the India tax view without anyone switching it), and an NPS account's
/// yearly contribution fills 80CCD(1B). EPF's yearly field asks for your
/// own share. With home currency AED a new policy still starts in AED.
/// Synthetic data only.
void main() {
  ProviderContainer c(Journey j) => j.app.container;

  Future<void> until(Journey j, bool Function() ready, String why) async {
    for (var i = 0; i < 80; i++) {
      if (ready()) return;
      await j.app.real(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await j.settle(2);
    }
    fail('timed out waiting for $why');
  }

  Future<T> value<T>(Journey j, ProviderListenable<AsyncValue<T>> p) async {
    late AsyncValue<T> v;
    final sub = c(j).listen(p, (_, n) => v = n, fireImmediately: true);
    try {
      await until(j, () => v.hasValue && !v.isLoading, '$p');
      return v.requireValue;
    } finally {
      sub.close();
    }
  }

  String total(TaxSection s) {
    final w = find.byKey(Key('tax-total-${s.name}'));
    expect(w, findsOneWidget, reason: 'no total for $s');
    return (w.evaluate().single.widget as Text).data!;
  }

  String inr(int minor) => Money.fmt(minor / 100, 'INR', decimals: false);

  Future<void> setHome(Journey j, HomeCurrency h) async {
    await j.app.real(() => c(j).read(homeCurrencyProvider.notifier).set(h));
    await j.settle(4);
  }

  Future<void> run(
    WidgetTester tester,
    Future<void> Function(Journey j) body,
  ) async {
    final j = await Journey.open(tester);
    await qaGuard(j.app, () async {
      await body(j);
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  }

  /// Adds a health policy through the real sheet, touching no currency.
  Future<InsurancePolicy> addHealth(Journey j, {void Function()? check}) async {
    await j.addFromWealth('policy');
    await j.tap(find.widgetWithText(Pill, PolicyKind.health.label));
    await j.type('policy-insurer', 'Sample Health');
    await j.tapKey('policy-date');
    await j.pickDate(const CalDate(2027, 2, 1));
    await j.tapKey('policy-more');
    check?.call();
    await j.type('policy-premium', '18000');
    await j.tapKey('policy-save');
    return (await j.app.real(
      () => c(j).read(insuranceStoreProvider).policies(),
    )).single;
  }

  testWidgets('INR home: a new policy starts in ₹ and counts for 80D', (
    tester,
  ) async {
    await run(tester, (j) async {
      await setHome(j, HomeCurrency.inr);
      final health = await addHealth(
        j,
        check: () {
          // The currency choice starts on the home currency.
          Pill pill(String t) =>
              tester.widget<Pill>(find.widgetWithText(Pill, t));
          expect(pill('INR').selected, isTrue);
          expect(pill('AED').selected, isFalse);
        },
      );
      expect(health.currency, 'INR');
      expect(health.premiumMinor, 1800000);

      await j.app.go('/insurance');
      expect(await value(j, indiaTaxRelevantProvider), isTrue);
      await j.settle();
      await j.tapKey('india-tax-entry');
      expect(find.byType(TaxSummaryScreen), findsOneWidget);
      await value(j, indiaTaxSummaryProvider(2026));
      await j.settle();
      expect(
        total(TaxSection.d80Self),
        '${inr(1800000)} of ${inr(2500000)} may count',
      );
    });
  });

  testWidgets('AED home: a new policy still starts in AED', (tester) async {
    await run(tester, (j) async {
      final health = await addHealth(j);
      expect(health.currency, 'AED');
    });
  });

  testWidgets('NPS: the yearly contribution fills 80CCD(1B); EPF asks for '
      'your own share', (tester) async {
    await run(tester, (j) async {
      await setHome(j, HomeCurrency.inr);
      await j.addFromWealth('retirement');
      await j.tapKey('retirement-scheme-nps');
      await j.type('retirement-balance', '250000');
      await j.tap(find.text('Use today'));
      await j.tap(find.text('More details'));
      final field = find.byKey(const Key('retirement-contribution'));
      expect(field, findsOneWidget, reason: 'NPS asks what you put in');
      expect(
        (tester.widget<TextField>(field).decoration!.hintText),
        'You put in each year',
      );
      // NPS keeps the typed balance: no rate is asked.
      expect(find.byKey(const Key('retirement-rate')), findsNothing);
      await j.type('retirement-contribution', '50000');
      await j.tapKey('retirement-save');

      final saved = (await j.app.real(
        () => c(j).read(holdingStoreProvider).holdings(),
      )).where((h) => h.kind == RetirementMeta.kind).single;
      final m = saved.retirement!;
      expect(m.scheme, RetirementScheme.nps);
      expect(m.yearlyContributionMinor, 5000000);
      expect(saved.currency, 'INR');

      await j.app.go('/insurance');
      expect(await value(j, indiaTaxRelevantProvider), isTrue);
      await j.settle();
      await j.tapKey('india-tax-entry');
      final s = await value(j, indiaTaxSummaryProvider(2026));
      await j.settle();
      expect(s.section(TaxSection.ccd1b).lines, hasLength(1));
      expect(
        total(TaxSection.ccd1b),
        '${inr(5000000)} of ${inr(5000000)} may count',
      );

      // EPF: the field asks for your own share (only that counts for 80C).
      await j.addFromWealth('retirement');
      await j.tapKey('retirement-scheme-epf');
      await j.tap(find.text('More details'));
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('retirement-contribution')))
            .decoration!
            .hintText,
        'Your own share each year',
      );
    });
  });
}
