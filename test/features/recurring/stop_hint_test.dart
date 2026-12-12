import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/recurring.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/features/recurring/stop_hint.dart';

Series sub(String cadence, int amountMinor, {String merchant = 'Netflix'}) =>
    Series(
      key: '$merchant#$cadence',
      merchant: merchant,
      cadence: cadence,
      intervalDays: 30,
      amountKind: 'fixed',
      typicalAmountMinor: amountMinor,
      lastAmountMinor: amountMinor,
      lastChargeOn: CalDate(2026, 12, 1),
      nextExpectedOn: CalDate(2027, 1, 1),
      occurrences: 4,
      firstChargeOn: CalDate(2026, 9, 1),
      categorySlug: null,
      isSubscription: true,
      status: 'active',
      anchorDay: 1,
    );

void main() {
  test('a monthly plan costs twelve charges a year', () {
    expect(yearlyCostMinor(sub('monthly', 5500)), 66000);
  });

  test('a quarterly plan costs four charges a year', () {
    expect(yearlyCostMinor(sub('quarterly', 9000)), 36000);
  });

  test('a yearly plan costs its own amount', () {
    expect(yearlyCostMinor(sub('yearly', 39900)), 39900);
  });

  test('Apple-billed plans point to the iPhone settings', () {
    expect(stopHint('Apple'), contains('Settings'));
    expect(stopHint('iCloud'), contains('Subscriptions'));
  });

  test('Google-billed plans point to the Play Store', () {
    expect(stopHint('Google'), contains('Play Store'));
    expect(stopHint('YouTube Premium'), contains('Play Store'));
  });

  test('anything else is cancelled with the company itself', () {
    final h = stopHint('Netflix');
    expect(h, contains('cancel with Netflix'));
    expect(h, isNot(contains('Play Store')));
    expect(h, isNot(contains('Settings')));
  });
}
