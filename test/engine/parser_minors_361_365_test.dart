import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/voice_entry.dart';

/// #361, #365 and the bare-"no" correction from #283. Synthetic only.
void main() {
  group('#361 unknown/afternoon are not merchants', () {
    test('"45 refund from unknown shop" is not Noon', () {
      final d = parseVoiceEntry('45 refund from unknown shop', spoken: true);
      expect(d.amount, 45);
      expect((d.merchant ?? '').toLowerCase(), isNot(contains('noon')));
      expect(d.categoryId, 'other_income');
    });
    test('"50 at noon" still books Noon', () {
      expect(parseVoiceEntry('50 at noon', spoken: true).merchant, 'Noon');
    });
    test('"30 coffee in the afternoon" has no Afternoon merchant', () {
      final d = parseVoiceEntry('30 coffee in the afternoon', spoken: true);
      expect(d.amount, 30);
      expect((d.merchant ?? '').toLowerCase(), isNot(contains('afternoon')));
    });
  });

  group('#283 bare correction', () {
    test('"50 at carrefour, no, 40" books 40', () {
      final d = parseVoiceEntry('50 at carrefour, no, 40', spoken: true);
      expect(d.amount, 40);
      expect(d.merchant, 'Carrefour');
    });
    test('"50 at carrefour no wait 60" still books 60', () {
      expect(
        parseVoiceEntry('50 at carrefour no wait 60', spoken: true).amount,
        60,
      );
    });
  });

  group('#365 landed bank cashback is named', () {
    final at = DateTime.utc(2026, 3, 12, 9);
    test('ENBD cashback credit merchant is Cashback', () {
      final p = defaultParserRegistry.parse(
        'AED 50.00 cashback has been credited to your card ending 1234.',
        sender: 'EMIRATESNBD',
        receivedAt: at,
      );
      expect(p?.amountMinor, 5000);
      expect(p?.merchantRaw, 'Cashback');
    });
    test('conditional cashback offer still never books', () {
      final p = defaultParserRegistry.parse(
        'Spend AED 2,000 and AED 50 cashback will be credited to your card.',
        sender: 'EMIRATESNBD',
        receivedAt: at,
      );
      expect(p, isNull);
    });
  });
}
