import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/capture_source.dart';
import 'package:pulse/features/capture/capture_guide_data.dart';

/// surya (8 Dec): "use my screenshots, the current guide doesn't have that".
/// The Apple Pay and bank text guides show his real iPhone screens for the
/// steps that matter, and every screenshot ships with the app.
void main() {
  test('guides show the real screenshots, and each one ships', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/guide/'));
    final wallet = guideFor(CaptureSource.wallet);
    final sms = guideFor(CaptureSource.bankSms);
    expect(
      wallet.map((s) => s.shot),
      containsAll([
        'assets/guide/wallet_record_payment.jpg',
        'assets/guide/wallet_map_fields.jpg',
      ]),
    );
    expect(
      sms.map((s) => s.shot),
      contains('assets/guide/sms_record_bank_text.jpg'),
    );
    for (final s in [...wallet, ...sms]) {
      if (s.shot != null) {
        expect(File(s.shot!).existsSync(), isTrue, reason: s.shot);
      }
    }
    // The mapping step names all three fields as surya's screen shows them.
    final map = wallet.firstWhere(
      (s) => s.shot == 'assets/guide/wallet_map_fields.jpg',
    );
    expect(
      map.body,
      allOf(contains('Amount'), contains('Merchant'), contains('Card or Pass')),
    );
  });
}
