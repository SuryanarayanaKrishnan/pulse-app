import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/cap_tracker.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/rewards.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/cap_providers.dart';
import 'package:pulse/features/cards/cap_watch_card.dart';

/// #581: the cap watch (Home) states each card's cap in the card's billing
/// currency.
CardCapStatus _status(String id, String currency, int spendMinor, double cap) {
  final spec = parseStructure({
    'unit': 'cashback',
    'point_value_aed': 1,
    'base_rate': 0.0,
    'rules': [
      {
        'name': 'Groceries',
        'categories': ['groceries'],
        'rate': 0.05,
        'monthly_cap_units': cap,
      },
    ],
  });
  return cardCapStatus(
    cardId: id,
    title: currency == 'INR' ? 'Sample Rupee Card' : 'Sample Dirham Card',
    spec: spec,
    spends: [Spend(spendMinor, 'groceries', 'sample')],
    cycleStart: const CalDate(2026, 12, 1),
    cycleEnd: const CalDate(2026, 12, 31),
    basis: CycleBasis.calendar,
    currency: currency,
  );
}

void main() {
  for (final b in Brightness.values) {
    testWidgets('rupee and dirham caps side by side (${b.name}, 2x text)', (
      tester,
    ) async {
      PulseTheme.useGoogleFonts = false;
      tester.view.physicalSize = const Size(393 * 3, 852 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      // ₹17,000 at 5% = ₹850 of a ₹1,000 cap; AED 5,000 = AED 250 of 300.
      final watch = [
        _status('in', 'INR', 1700000, 1000),
        _status('ae', 'AED', 500000, 300),
      ];
      expect(watch.first.level, CapLevel.near);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            capWatchProvider.overrideWith((ref) async => watch),
            capNotifyProvider.overrideWith((ref) async {}),
            nextBestProvider.overrideWith((ref) async => null),
          ],
          child: MaterialApp(
            theme: b == Brightness.dark ? PulseTheme.dark : PulseTheme.light,
            home: Scaffold(body: ListView(children: const [CapWatchCard()])),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.text('₹150 cashback left, about ₹3,000 more spend.'),
        findsOneWidget,
      );
      expect(
        find.text('AED 50 cashback left, about AED 1,000 more spend.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
