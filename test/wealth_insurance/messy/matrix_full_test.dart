import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/currency/home_currency.dart';

import 'messy_kit.dart';
import 'messy_sweep.dart';

/// The hardest setting, every messy item's page and sheet opened: 320 pt
/// wide at 2x text, light and dark, AED and ₹ at home.
void main() {
  for (final dark in [false, true]) {
    for (final home in HomeCurrency.values) {
      final cfg = MessyConfig(320, 2.0, dark, home);
      testWidgets(
        'messy sweep, every item, $cfg',
        (tester) async {
          final (fresh, known) = splitKnown(await runMessySweep(tester, cfg));
          // ignore: avoid_print
          if (known.isNotEmpty) print('KNOWN ($cfg):\n${known.join('\n')}');
          expect(fresh, isEmpty, reason: fresh.join('\n'));
        },
        timeout: const Timeout(Duration(minutes: 10)),
        skip: messySkip(cfg, everyItem: true) != null,
      );
    }
  }
}
