import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/subscriptions.dart' show SubRadar;
import 'package:pulse/data/recurring_providers.dart' show subRadarProvider;
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/home/dashboard/dashboard_controller.dart';
import 'package:pulse/features/home/dashboard/dashboard_layout.dart';

late MockPulseRepository repo;

Future<void> pumpHome(WidgetTester t, {bool allReviewed = false}) async {
  PulseTheme.useGoogleFonts = false;
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  repo = MockPulseRepository(latency: Duration.zero);
  if (allReviewed)
    await repo.setReviewed([
      for (final x in await repo.transactions()) x.id,
    ], true);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        subRadarProvider.overrideWith((ref) async => const SubRadar([])),
        kvStoreProvider.overrideWithValue(
          MemoryKvStore()
            ..data[DashboardController.calmMigrationKey] = '1'
            ..data[DashboardController.storageKey] = DashboardLayout.defaults()
                .calmed()
                .withLegacyExtras()
                .encode(),
        ),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: const PulseApp(),
    ),
  );
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(seconds: 3));
}

void main() {
  testWidgets('Home shows how many are waiting and opens the list', (t) async {
    await pumpHome(t);
    final n = (await repo.transactions()).where((x) => !x.reviewed).length;
    expect(n, greaterThan(0));
    await t.scrollUntilVisible(
      find.text('$n to review'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('$n to review'), findsOneWidget);
    // Lift it clear of the floating tab bar before tapping.
    await t.ensureVisible(find.text('$n to review'));
    await t.pumpAndSettle();
    // Only when it sits low, behind the bar: a drag from near the top would
    // push it off the screen instead.
    final screenH = t.view.physicalSize.height / t.view.devicePixelRatio;
    if (t.getCenter(find.text('$n to review')).dy > screenH - 160) {
      await t.drag(find.byType(Scrollable).first, const Offset(0, -120));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('$n to review'));
    await t.pumpAndSettle();
    expect(find.text('$n to check'), findsOneWidget);
    expect(find.byKey(const Key('review-accept-all')), findsOneWidget);
    // Clearing one updates the Home count on the way back.
    await t.tap(find.byTooltip('Looks right').first);
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Close'));
    await t.pumpAndSettle();
    expect(find.text('${n - 1} to review'), findsOneWidget);
  });

  testWidgets('Home keeps the review row, calm, when nothing waits', (t) async {
    await pumpHome(t, allReviewed: true);
    // Home is a long scroll: bring the row into view before reading it.
    await t.scrollUntilVisible(
      find.text('Nothing to review'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Nothing to review'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d+ to review')), findsNothing);
  });

  testWidgets(
    'a sheet opened from a tab covers the tab bar, so its buttons are reachable',
    (t) async {
      await pumpHome(t);
      expect(
        find.text('Wealth').hitTestable(),
        findsOneWidget,
        reason: 'tab bar is usable before',
      );
      // Lift the row clear of the floating split pill before tapping:
      // the pill is wider than the old + Add and covers this row's centre.
      await t.drag(find.byType(Scrollable).first, const Offset(0, -160));
      await t.pumpAndSettle();
      await t.tap(find.text('Which card should I use?'));
      await t.pumpAndSettle();
      expect(find.byType(SheetScaffold), findsOneWidget);
      expect(
        find.text('Wealth').hitTestable(),
        findsNothing,
        reason: 'the sheet and its barrier sit above the tab bar',
      );
    },
  );
}
