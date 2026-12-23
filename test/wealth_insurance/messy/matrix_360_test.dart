import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/currency/home_currency.dart';

import 'messy_kit.dart';
import 'messy_sweep.dart';

/// Every new Wealth and insurance page (two of each kind opened, with
/// their sheets; matrix_full_test opens all) over messy data at 360 pt
/// wide: light and dark, text at 1x, 1.5x and 2x, AED and ₹ at home. No
/// framework error, no text off screen or on text, no NaN or Infinity, no
/// amount cut short, ₹ in lakh and crore grouping.
void main() {
  for (final scale in messyScales) {
    for (final dark in [false, true]) {
      for (final home in HomeCurrency.values) {
        final cfg = MessyConfig(360, scale, dark, home);
        testWidgets(
          'messy sweep $cfg',
          (tester) async {
            final (fresh, known) = splitKnown(
              await runMessySweep(tester, cfg, details: 2),
            );
            // ignore: avoid_print
            if (known.isNotEmpty) print('KNOWN ($cfg):\n${known.join('\n')}');
            expect(fresh, isEmpty, reason: fresh.join('\n'));
          },
          timeout: const Timeout(Duration(minutes: 8)),
          skip: messySkip(cfg) != null,
        );
      }
    }
  }
}
