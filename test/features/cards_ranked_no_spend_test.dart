// Compare cards before any card spending: no column of "AED 0" and "0%",
// no "Fee > rewards" or "Underused" judged on nothing, and a plain line
// saying why. With spending, the usual figures show.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/demo_seed.dart';
import 'package:pulse/data/local/database.dart';

import '../qa/harness.dart';
import '../qa/seed.dart';

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 12, 18, 9));
  tearDown(() => AppClock.source = DateTime.now);

  Iterable<String> zeros(WidgetTester tester) => [
    for (final w in tester.widgetList<Text>(find.byType(Text)))
      if (w.data != null &&
          RegExp(r'(^|\s)(AED 0(\.00)?|0%)($|\s|·)').hasMatch(w.data!))
        w.data!,
  ];

  testWidgets('cards with no spending this month: words, not AED 0', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      size: const Size(390, 844),
      dpr: 1,
    );
    await qaGuard(app, () async {
      // Three cards; the payments are on the bank account, not the cards.
      await seedTypical(app);
      await app.go('/cards-ranked');
      expect(find.byKey(const Key('ranked_no_spend')), findsOneWidget);
      expect(find.text('Not used this month · no fee'), findsOneWidget);
      expect(find.text('Fee > rewards'), findsNothing);
      expect(find.text('Underused'), findsNothing);
      expect(find.text('Worth a look'), findsNothing);
      for (final tab in ['Rewards', 'Return']) {
        await tester.tap(find.text(tab));
        await app.settle(2);
        expect(zeros(tester), isEmpty, reason: tab);
      }
      expect(zeros(tester), isEmpty);
      // Net value: no ranking of fees against AED 0 rewards.
      final net = find.byKey(const Key('net_value_no_spend'));
      await tester.scrollUntilVisible(net, 200);
      expect(net, findsOneWidget);
      expect(zeros(tester), isEmpty);
      expect(
        app.errors.drain().where((e) => !e.contains('MissingPlugin')),
        isEmpty,
      );
    });
    await shutDown(tester);
  });

  testWidgets('cards with spending keep their share, rewards and ranks', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.demo,
      location: '/cards-ranked',
      size: const Size(390, 844),
      dpr: 1,
    );
    await qaGuard(app, () async {
      await app.settle(6);
      expect(find.byKey(const Key('ranked_no_spend')), findsNothing);
      expect(find.text('Share of your card spending this month.'), findsOne);
      expect(find.text('1'), findsWidgets);
      expect(find.textContaining('spent ·'), findsWidgets);
    });
    await shutDown(tester);
  });

  testWidgets('no cards at all: says to add them, not that spending is low', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/cards-ranked',
      size: const Size(390, 844),
      dpr: 1,
    );
    await qaGuard(app, () async {
      await app.settle(4);
      expect(find.byKey(const Key('ranked_no_cards')), findsOneWidget);
      expect(find.byKey(const Key('ranked_no_spend')), findsNothing);
    });
    await shutDown(tester);
  });

  testWidgets('demo household: a card that earns nothing shows a dash', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/cards-ranked',
      size: const Size(390, 844),
      dpr: 1,
      demo: () => openDemoHousehold(
        open: () => PulseDatabase(NativeDatabase.memory()),
        bundledCatalog: () async =>
            File('assets/catalog/cards.json').readAsStringSync(),
      ),
    );
    await qaGuard(app, () async {
      await app.settle(10);
      expect(find.byKey(const Key('ranked_no_spend')), findsNothing);
      // Tabby earns no rewards: said in words, never "AED 0 earned".
      expect(find.textContaining('no rewards'), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('Best card for each category'),
        200,
      );
      // Named once, not "Tabby Tabby Card".
      expect(find.text('Tabby Card'), findsWidgets);
      expect(find.text('Tabby Tabby Card'), findsNothing);
      expect(zeros(tester), isEmpty);
    });
    await shutDown(tester);
  });
}
