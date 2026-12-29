import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';

import '../journeys/journey_kit.dart';

/// The Insurance card on Wealth totals yearly premiums in the home currency
/// (#621): with ₹ picked, an AED premium and a rupee premium add up in ₹.
void main() {
  testWidgets('INR home: the premiums total reads in ₹, AED home in AED', (
    tester,
  ) async {
    await journey(tester, (j) async {
      final svc = j.app.container.read(insuranceServiceProvider);
      await j.app.real(() async {
        await svc.savePolicy(
          const InsurancePolicy(
            id: '',
            kind: PolicyKind.health,
            insurer: 'Sample Health',
            renewsOn: CalDate(2027, 6, 1),
            premiumMinor: 120000, // AED 1,200 a year
          ),
        );
        await svc.savePolicy(
          const InsurancePolicy(
            id: '',
            kind: PolicyKind.motor,
            insurer: 'Sample Motor',
            currency: 'INR',
            renewsOn: CalDate(2027, 8, 1),
            premiumMinor: 2400000, // ₹24,000 a year
          ),
        );
      });
      final book = await j.app.real(
        () => j.app.container.read(priceBookProvider.future),
      );
      final aedToInr = book.fxTo('AED', 'INR')!;

      Future<String> line() async {
        j.app.container
          ..invalidate(policiesProvider)
          ..invalidate(insuranceSummaryProvider);
        await j.app.go('/wealth-section/insuranceValue');
        await j.settle(4);
        final row = find.byKey(const Key('insurance-section'));
        await j.reveal(row);
        expect(row, findsOneWidget);
        return [
          for (final e
              in find
                  .descendant(of: row, matching: find.byType(RichText))
                  .evaluate())
            (e.widget as RichText).text.toPlainText(),
        ].join(' | ');
      }

      await j.app.real(
        () => j.app.container
            .read(homeCurrencyProvider.notifier)
            .set(HomeCurrency.inr),
      );
      final want = Money.fmt(
        (120000 * aedToInr + 2400000).round() / 100,
        'INR',
        decimals: false,
      );
      final inr = await line();
      expect(inr, contains('$want a year'), reason: inr);
      expect(inr, contains('a year'), reason: inr);
      expect(inr, isNot(contains('AED 1')), reason: inr);
      expect(find.textContaining('AED premiums shown in INR'), findsOneWidget);

      await j.app.real(
        () => j.app.container
            .read(homeCurrencyProvider.notifier)
            .set(HomeCurrency.aed),
      );
      final aed = await line();
      expect(aed, contains('AED'), reason: aed);
      expect(aed, isNot(contains('₹')), reason: aed);
      expect(find.textContaining('INR premiums shown in AED'), findsOneWidget);
    });
  });
}
