import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/data/last_month_offer.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/features/reports/reports_screen.dart';

import '../../qa/harness.dart';
import '../onboarding/found_fixture.dart';

/// Synthetic only. "Where last month went" (#729): on "Everything found",
/// and as an offer on Home once history came in.
List<Transaction> _txs() => [
  foundTx('a', 'Carrefour', 900, SpendCategory.groceries, 20),
  foundTx('b', 'Talabat', 300, SpendCategory.dining, 21),
  foundTx('c', 'ENOC', 200, SpendCategory.transport, 22),
  foundTx('d', 'Noon', 100, SpendCategory.shopping, 23),
  foundTx('e', 'VOX', 50, SpendCategory.entertainment, 24),
  // This month: not in it.
  foundTx('f', 'Carrefour', 777, SpendCategory.groceries, 1),
];

Future<QaApp> _open(
  WidgetTester tester, {
  required MemoryKvStore kv,
  String location = '/home',
  double scale = 1,
  bool dark = false,
  Size size = const Size(375, 2400),
}) => launchApp(
  tester,
  data: QaData.empty,
  location: location,
  size: size,
  dpr: 1,
  textScale: scale,
  dark: dark,
  overrides: [
    transactionsProvider.overrideWith((ref) async => _txs()),
    recurringTodayProvider.overrideWithValue(foundToday),
    kvStoreProvider.overrideWithValue(kv),
  ],
);

MemoryKvStore _cameIn([int daysAgo = 0]) =>
    MemoryKvStore()
      ..data[lastMonthOfferKey] = foundToday.addDays(-daysAgo).toIso();

void main() {
  final card = find.byKey(const Key('last-month'));

  testWidgets('"Everything found" shows the month by category and opens '
      'Reports on that month', (tester) async {
    final app = await _open(
      tester,
      kv: MemoryKvStore(),
      location: '/everything-found',
    );
    await qaGuard(app, () async {
      expect(find.text('Where last month went'), findsOneWidget);
      expect(
        find.text(
          '1 Nov to 30 Nov · AED 1,550 in the 5 payments Pulse has '
          'read',
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('last-month-groceries')),
          matching: find.text('AED 900'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('last-month-hide')), findsNothing);
      final open = find.byKey(const Key('last-month-reports'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      await app.settle(8);
      expect(find.byType(ReportsScreen), findsOneWidget);
      expect(find.text('November 2026'), findsOneWidget);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('Home offers it after history came in; Hide keeps it away', (
    tester,
  ) async {
    final kv = _cameIn();
    final app = await _open(tester, kv: kv);
    await qaGuard(app, () async {
      expect(card, findsOneWidget);
      // Three named, the rest as one row that adds up.
      expect(
        find.descendant(
          of: find.byKey(const Key('last-month-other')),
          matching: find.text('AED 150'),
        ),
        findsOneWidget,
      );
      final hide = find.byKey(const Key('last-month-hide'));
      await tester.ensureVisible(hide);
      await tester.tap(hide);
      await app.settle(4);
      expect(card, findsNothing);
      expect(kv.data[lastMonthHiddenKey], '2026-11-01');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('no history brought in, or a month ago: no offer', (
    tester,
  ) async {
    for (final kv in [MemoryKvStore(), _cameIn(30)]) {
      final app = await _open(tester, kv: kv);
      await qaGuard(app, () async => expect(card, findsNothing));
      await shutDown(tester);
    }
  });

  testWidgets('fits a small phone at double text size, in the dark', (
    tester,
  ) async {
    final app = await _open(
      tester,
      kv: _cameIn(),
      scale: 2,
      dark: true,
      size: const Size(375, 667),
    );
    await qaGuard(app, () async {
      await tester.scrollUntilVisible(
        find.byKey(const Key('last-month-hide')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });
}
