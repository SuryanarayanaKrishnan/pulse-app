import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/remittance_providers.dart';
import 'package:pulse/features/remittance/remittance_screen.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:pulse/features/tour/tour_screen.dart';

void main() {
  setUp(() => PulseTheme.useGoogleFonts = false);

  testWidgets('tour dots speak one step summary', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tourKvProvider.overrideWithValue(MemoryKvStore()),
          analyticsProvider.overrideWithValue(NoopAnalytics()),
        ],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: TourScreen(onFinished: (_) {}),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel('Tour step 1 of 5'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('remittance empty state offers capture check', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [remittancesProvider.overrideWith((ref) async => const [])],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: const RemittanceScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Nothing sent home yet'), findsOneWidget);
    expect(find.byKey(const Key('remit_empty_connections')), findsOneWidget);
    expect(find.text('Check capture is on'), findsOneWidget);
  });
}
