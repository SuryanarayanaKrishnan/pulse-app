// The one-line marks where things happen (#662): opening Search, a Cards
// pane or a Why sheet tells the intros, in the real app.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/why_number.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/tour/intro/intro_marks.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:pulse/features/why/why_sheet.dart';

/// Every walkthrough and tip already seen, so nothing covers the screen.
MemoryKvStore _seenAll() {
  final kv = MemoryKvStore()..data['tour.seen'] = '1';
  for (final t in TipTab.values) {
    kv.data['tips.seen.${t.key}'] = '1';
  }
  for (final s in CoachScreen.values) {
    kv.data['coach.seen.${s.key}'] = '1';
  }
  return kv;
}

Future<ProviderContainer> _app(
  WidgetTester tester,
  String location,
  MemoryKvStore kv,
) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(390, 844) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tourKvProvider.overrideWithValue(kv),
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: PulseApp(initialLocation: location),
    ),
  );
  await _settle(tester);
  return ProviderScope.containerOf(tester.element(find.byType(PulseApp)));
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

String _key(IntroFact f) => IntroMarksController.keyOf(f);

void main() {
  testWidgets('opening Search marks it, and keeps the mark', (tester) async {
    final kv = _seenAll();
    final c = await _app(tester, '/home', kv);
    expect(c.read(introMarksProvider), isNot(contains(IntroFact.openedSearch)));
    await tester.tap(find.byKey(const Key('open_search')));
    await _settle(tester);
    expect(find.byKey(const Key('features-search')), findsOneWidget);
    expect(c.read(introMarksProvider), contains(IntroFact.openedSearch));
    expect(kv.data[_key(IntroFact.openedSearch)], isNotNull);
  });

  testWidgets('a link to the Combos pane marks Combos; Cards alone does not', (
    tester,
  ) async {
    final kv = _seenAll();
    var c = await _app(tester, '/cards', kv);
    expect(c.read(introMarksProvider), isEmpty);
    expect(kv.data[_key(IntroFact.openedCombos)], isNull);

    await tester.pumpWidget(const SizedBox());
    c = await _app(tester, '/cards?pane=combos', kv);
    expect(c.read(introMarksProvider), {IntroFact.openedCombos});
    expect(kv.data[_key(IntroFact.openedCombos)], isNotNull);
  });

  testWidgets('switching Cards to Offers marks Offers', (tester) async {
    final kv = _seenAll();
    final c = await _app(tester, '/cards', kv);
    await tester.tap(find.text('Offers').first);
    await _settle(tester);
    expect(c.read(introMarksProvider), contains(IntroFact.openedOffers));
    expect(c.read(introMarksProvider), isNot(contains(IntroFact.openedCombos)));
  });

  testWidgets('a Why sheet marks Why', (tester) async {
    PulseTheme.useGoogleFonts = false;
    final container = ProviderContainer(
      overrides: [
        tourKvProvider.overrideWithValue(MemoryKvStore()),
        transactionsProvider.overrideWith((ref) async => const []),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: PulseTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showWhySheet(
                  context,
                  (all) => whySpent(
                    all,
                    today: const CalDate(2026, 11, 20),
                    total: 0,
                  ),
                ),
                child: const Text('why'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(container.read(introMarksProvider), isEmpty);
    await tester.tap(find.text('why'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('why_sheet')), findsOneWidget);
    expect(container.read(introMarksProvider), {IntroFact.openedWhy});
  });
}
