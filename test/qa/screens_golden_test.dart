import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/best_moves.dart';
import 'package:pulse/data/card_combos.dart';

import 'harness.dart';
import 'tolerant_comparator.dart';
import 'seed.dart';
import 'screen_matrix_test.dart' show routes;

/// A screenshot of every screen, light and dark, on a fresh install (the data
/// a new tester sees), drawn with real typefaces so a reviewer - or a diff -
/// can actually read it. Plus the five tabs on the smallest iPhone and at
/// large text, where layouts break first.
///
/// A change that moves pixels fails the test; look at test/qa/failures/ and
/// either fix the screen or refresh on purpose:
///   flutter test test/qa/screens_golden_test.dart --update-goldens
///
/// Dates in headers move with the calendar, so a small area of difference is
/// tolerated; a changed layout is not.
/// Seen-combos already loaded (nothing seen): the Combos/Cards badge dot
/// must not depend on async KV timing or test order.
class _LoadedSeenCombos extends SeenCombosController {
  @override
  ({bool loaded, Set<String> ids}) build() => (loaded: true, ids: const {});
}

String _slug(String route) =>
    route == '/' ? 'root' : route.substring(1).replaceAll('/', '_');

void main() {
  final base = goldenFileComparator as LocalFileComparator;
  // Pin the date and time of day so a picture never depends on when it is taken.
  setUp(() => AppClock.source = () => DateTime(2026, 11, 20, 10));
  tearDown(() => AppClock.source = DateTime.now);
  setUpAll(
    () => goldenFileComparator = TolerantGoldenComparator(
      base.basedir.resolve('screens_golden_test.dart'),
      0.01,
    ),
  );
  tearDownAll(() => goldenFileComparator = base);

  Future<void> shoot(
    WidgetTester tester,
    String route,
    String file, {
    required bool dark,
    required Size size,
    double scale = 1.0,
    bool typical = false,
  }) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: route,
      dark: dark,
      size: size,
      dpr: 1,
      textScale: scale,
      overrides: [seenCombosProvider.overrideWith(_LoadedSeenCombos.new)],
    );
    if (typical) await seedTypical(app);
    await app.settle(10);
    if (typical) {
      // Typical seeds resolve async badges/dots on real async work; wait
      // in real time (fake-time pumps would expire coach tips) so the
      // capture is deterministic regardless of test order.
      for (var i = 0; i < 100; i++) {
        final seen = app.container.read(seenCombosProvider);
        final combos = app.container.read(cardCombosProvider);
        if (seen.loaded && combos.value != null) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      await tester.pump();
    }
    // Restore the binding's FlutterError.onError before asserting: while
    // the harness ErrorLog is installed it swallows failures (and an
    // expect failure then trips the binding's onError assertion and hangs
    // the run instead of reporting the diff) — #456.
    app.errors.uninstall();
    try {
      await expectLater(
        find.byType(WidgetsApp),
        matchesGoldenFile('screens/$file.png'),
      );
    } finally {
      await shutDown(tester);
    }
  }

  for (final dark in [false, true]) {
    for (final route in routes) {
      testWidgets('golden ${_slug(route)} ${dark ? "dark" : "light"}', (
        tester,
      ) async {
        await shoot(
          tester,
          route,
          '${_slug(route)}_${dark ? "dark" : "light"}',
          dark: dark,
          size: const Size(393, 852),
        );
      });
    }
  }
  for (final dark in [false, true]) {
    for (final tab in [
      'home',
      'budget',
      'cards',
      'splits',
      'wealth',
      'activity',
    ]) {
      testWidgets('golden $tab typical ${dark ? "dark" : "light"}', (
        tester,
      ) async {
        await shoot(
          tester,
          '/$tab',
          'typical_${tab}_${dark ? "dark" : "light"}',
          dark: dark,
          size: const Size(393, 852),
          typical: true,
        );
      });
    }
  }
  for (final tab in ['home', 'budget', 'cards', 'splits', 'wealth']) {
    testWidgets('golden $tab small phone', (tester) async {
      await shoot(
        tester,
        '/$tab',
        'typical_${tab}_se',
        dark: false,
        size: const Size(375, 667),
        typical: true,
      );
    });
    testWidgets('golden $tab large text', (tester) async {
      await shoot(
        tester,
        '/$tab',
        'typical_${tab}_large_text',
        dark: false,
        size: const Size(393, 852),
        scale: 1.6,
        typical: true,
      );
    });
  }
}
