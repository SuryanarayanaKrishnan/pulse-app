import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/bugreport/capture_sample.dart';
import 'package:pulse/bugreport/report.dart';
import 'package:pulse/core/engine/sms_parser.dart';

const _device = DeviceSnapshot(
  appVersion: '1',
  build: '1',
  platform: 'android',
  osVersion: '14',
  locale: 'en-AE',
  theme: 'light',
  route: '/x',
);

void main() {
  test(
    'amounts, cards, accounts, phones and names are masked; wording stays',
    () {
      final out = anonymiseBankText(
        'Dear Ahmed Khan, Purchase of AED 1,250.75 with Credit Card ending 4821 at NOON.COM, DUBAI on 02-DEC-2026 10:15. '
        'Avl Cr. Limit is AED 15,000.00. Ref 99887766. Call 800 2200 or +971501234567 or mail a.b@bank.ae https://x.ae/p?id=1',
      );
      expect(out, contains('AED 9,999.99'));
      expect(out, contains('AED 99,999.99'));
      expect(out, contains('ending 0000'));
      expect(out, contains('NOON.COM'));
      expect(out, contains('02-DEC-2026'));
      expect(out, contains('10:15'));
      expect(out, contains('Dear Customer'));
      for (final secret in [
        '1,250',
        '4821',
        'Ahmed',
        '99887766',
        '501234567',
        'a.b@bank.ae',
        'id=1',
      ]) {
        expect(out, isNot(contains(secret)), reason: secret);
      }
    },
  );

  test('a masked sample still parses the same way', () {
    const raw =
        'Purchase of AED 1,250.75 with Credit Card ending 4821 at NOON.COM, DUBAI. Avl Cr. Limit is AED 15,000.00';
    final a = defaultParserRegistry.parse(raw, sender: 'ENBD')!;
    final b = defaultParserRegistry.parse(
      anonymiseBankText(raw),
      sender: 'ENBD',
    )!;
    expect(b.merchantRaw, a.merchantRaw);
    expect(b.direction, a.direction);
    expect(b.last4, '0000');
    expect(b.amountMinor, 999999);
  });

  test(
    'the report carries a machine-readable block and never a phone number',
    () {
      final r = buildCaptureReport(
        kind: CaptureFeedbackKind.missed,
        text: 'Thank you for using card ending 1234 for AED 45.00 at SPINNEYS',
        sender: '+971501234567',
        device: _device,
        now: DateTime.utc(2026, 12, 2),
      );
      expect(r.title, startsWith('[Bug] Capture: missed bank text'));
      expect(r.note, contains('```capture-sample'));
      expect(r.note, contains('sender: phone-number'));
      expect(r.note, contains('for AED 99.99 at SPINNEYS'));
      expect(r.toMarkdown(), isNot(contains('1234')));
    },
  );
}
