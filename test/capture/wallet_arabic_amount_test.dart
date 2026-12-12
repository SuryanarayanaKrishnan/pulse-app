import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/apple_shortcut.dart';

/// An iPhone set to Arabic writes the Wallet amount with the dirham sign
/// after it, and sometimes with Arabic digits and separators. Invented
/// shops and amounts.
void main() {
  final now = DateTime.utc(2026, 12, 10, 12);

  for (final (text, minor) in [
    ('Emirates NBD Visa\nSALT CAFE\n3,551.44 د.إ.', 355144),
    ('SALT CAFE\n45.50 د.إ', 4550),
    ('SALT CAFE ٣٬٥٥١٫٤٤ د.إ.', 355144),
    ('SALT CAFE\n12 درهم', 1200),
  ]) {
    test('reads ${text.replaceAll('\n', ' / ')}', () {
      final w = ShortcutTransaction.fromWalletText(text, now: now);
      expect(w, isNotNull);
      expect(w!.amountMinor, minor);
      expect(w.currency, 'AED');
      expect(w.merchant.toUpperCase(), contains('SALT'));
    });
  }

  test('a mapped amount field with the dirham sign', () {
    final w = ShortcutTransaction.tryParse(
      Uri.parse(
        'pulse://ingest?amount=${Uri.encodeComponent('88.20 د.إ.')}'
        '&merchant=SALT%20CAFE',
      ),
      now: now,
    );
    expect(w, isNotNull);
    expect(w!.amountMinor, 8820);
    expect(w.currency, 'AED');
  });
}
