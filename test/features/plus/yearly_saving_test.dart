// The yearly saving is worked out from the prices, never typed in (#730).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/coach/coach.dart' show CoachHost;
import 'package:pulse/features/plus/plus_screens.dart';
import 'package:pulse/features/tour/tour_progress.dart' show tourKvProvider;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('twelve months of monthly, minus yearly', () {
    const monthly = PlusOffer('m', 'Monthly', 10, 'month');
    const yearly = PlusOffer('y', 'Yearly', 90, 'year');
    expect(yearlySavingAed(yearly, monthly), 30);
    expect(
      yearlySavingAed(const PlusOffer('y', 'Yearly', 120, 'year'), monthly),
      isNull,
      reason: 'no saving, nothing to say',
    );
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the paid page shows the saving its prices give, x$scale', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      PulseTheme.useGoogleFonts = false;
      tester.view.physicalSize = const Size(750, 1334);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final kv = MemoryKvStore();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            kvStoreProvider.overrideWithValue(kv),
            tourKvProvider.overrideWithValue(kv),
          ],
          child: MaterialApp(
            theme: PulseTheme.light,
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const PlusPaywallScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CoachHost), findsOneWidget);
      final m = plusOffers.firstWhere((o) => o.period == 'month').priceAed;
      final y = plusOffers.firstWhere((o) => o.period == 'year').priceAed;
      final line = find.text('Saves AED ${12 * m - y} a year');
      await tester.scrollUntilVisible(
        line,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(line, findsOneWidget);
      expect(find.textContaining('months free'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
