import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/currency/home_currency.dart';

import '../../qa/extremes_test.dart' show seedExtremes;
import '../../qa/harness.dart';
import '../journeys/journey_kit.dart';
import 'messy_kit.dart';
import 'messy_seed.dart';

/// Home, Budget and Cards with the home currency in ₹ (and AED), over the
/// qa extremes (zero, negative, huge and right-to-left spending, cards with
/// odd limits) plus the messy Wealth set, and the Gmail Plus lines on
/// Connections on the free plan. Same checks as the Wealth sweep.
const _routes = [
  '/home',
  '/budget',
  '/cards',
  '/activity',
  '/settings/connections',
  '/settings/money',
];

const _configs = [
  MessyConfig(320, 2.0, true, HomeCurrency.inr),
  MessyConfig(320, 1.0, false, HomeCurrency.inr),
  MessyConfig(360, 1.5, false, HomeCurrency.inr),
  MessyConfig(390, 1.5, true, HomeCurrency.inr),
  MessyConfig(430, 2.0, false, HomeCurrency.inr),
  MessyConfig(320, 2.0, false, HomeCurrency.aed),
];

void main() {
  for (final cfg in _configs) {
    testWidgets('ledger screens, messy data, $cfg', (tester) async {
      final j = await Journey.open(
        tester,
        dark: cfg.dark,
        textScale: cfg.scale,
      );
      tester.view.physicalSize = Size(cfg.width * 3, cfg.height * 3);
      tester.view.devicePixelRatio = 3;
      await j.settle(2);
      final s = Sweep(j, cfg);
      await qaGuard(j.app, () async {
        await s.setHome();
        await seedExtremes(j.app);
        await seedMessy(j);
        for (final r in _routes) {
          await j.app.go(r);
          await s.sweep(r);
        }
      });
      await shutDown(tester);
      final (fresh, known) = splitKnown(s.failures);
      // ignore: avoid_print
      if (known.isNotEmpty) print('KNOWN ($cfg):\n${known.join('\n')}');
      expect(fresh, isEmpty, reason: fresh.join('\n'));
    }, timeout: const Timeout(Duration(minutes: 6)));
  }
}
