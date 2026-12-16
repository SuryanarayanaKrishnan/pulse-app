import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/splits/quick_split.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// "It's not intuitive how to change split details: it defaults to 50/50
/// but how can I select exact?" (#497, build 51, a group). The choice
/// between equal, exact amounts and percentages sits right under the
/// amount, says what is left to assign as you type, and the save waits
/// until the shares add up.
void main() {
  Future<(QaApp, SplitGroup)> open(WidgetTester tester) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 16, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    final repo = app.container.read(repositoryProvider);
    await app.real(() => addSplitPerson(repo, 'Ali'));
    invalidateLedgerIn(app.container);
    await app.settle();
    final groups = await app.real(() => repo.splitGroups());
    return (app, groups.firstWhere((g) => g.name == 'Ali'));
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  String left(WidgetTester t) => t.widget<Text>(key('split-left')).data!;
  bool saveEnabled(WidgetTester t) =>
      t.widget<PrimaryButton>(key('split-save')).onPressed != null;

  testWidgets('exact amounts: one tap under the amount, live amount left, '
      'save waits until it adds up', (tester) async {
    final (app, ali) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/group/${ali.id}');
      await tester.tap(find.byKey(const Key('group-add-expense')));
      await app.settle();
      await tester.tap(find.byKey(const Key('group-add-new')));
      await app.settle();
      await tester.enterText(key('split-title'), 'Dinner');
      await tester.enterText(key('split-amount'), '200');
      await app.settle(2);

      // Equal to start with, and the other ways are right there, directly
      // under the amount field (not at the bottom of the sheet).
      expect(find.text('AED 100.00 each'), findsOneWidget);
      expect(key('split-left'), findsNothing);
      expect(saveEnabled(tester), isTrue);
      final amountBox = tester.getRect(key('split-amount'));
      final exact = key('split-mode-amounts');
      expect(exact, findsOneWidget);
      expect(find.text('Exact AED'), findsOneWidget);
      expect(find.text('By %'), findsOneWidget);
      final modeTop = tester.getRect(find.byKey(const Key('split-mode'))).top;
      expect(modeTop - amountBox.bottom, lessThan(40));
      expect(
        modeTop,
        lessThan(tester.getRect(key('split-with')).top),
        reason: 'the split choice comes before the people list',
      );

      await tester.tap(exact);
      await app.settle(2);
      expect(left(tester), 'AED 200.00 left to assign.');
      expect(saveEnabled(tester), isFalse);

      await tester.enterText(key('split-share-Ali'), '120');
      await app.settle(2);
      // One left: mine is the rest, and it adds up.
      expect(
        tester.widget<TextField>(key('split-share-You')).controller!.text,
        '80.00',
      );
      expect(left(tester), 'Adds up.');
      expect(saveEnabled(tester), isTrue);

      // Too much: says so, save waits.
      await tester.enterText(key('split-share-You'), '100');
      await app.settle(2);
      expect(left(tester), 'Shares are AED 20.00 more than the total.');
      expect(saveEnabled(tester), isFalse);
      await tester.enterText(key('split-share-You'), '80');
      await app.settle(2);
      expect(saveEnabled(tester), isTrue);

      await tester.ensureVisible(key('split-save'));
      await tester.tap(key('split-save'));
      await app.settle(8);
      final g = (await app.real(
        () => app.container.read(repositoryProvider).splitGroups(),
      )).firstWhere((g) => g.id == ali.id);
      final e = g.expenses.firstWhere((x) => x.title == 'Dinner');
      final aliId = g.members.firstWhere((m) => m.id != 'me').id;
      expect(e.shares, {'me': 80.0, aliId: 120.0});
    });
    await shutDown(tester);
  });

  testWidgets('by %: amount left in %, save waits; back to equal saves '
      'an equal split', (tester) async {
    final (app, ali) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/group/${ali.id}');
      await tester.tap(find.byKey(const Key('group-add-expense')));
      await app.settle();
      await tester.tap(find.byKey(const Key('group-add-new')));
      await app.settle();
      await tester.enterText(key('split-title'), 'Taxi');
      await tester.enterText(key('split-amount'), '60');
      await app.settle(2);
      await tester.tap(key('split-mode-percent'));
      await app.settle(2);
      await tester.enterText(key('split-share-You'), '30');
      await tester.enterText(key('split-share-Ali'), '30');
      await app.settle(2);
      expect(left(tester), '40% left to assign.');
      expect(saveEnabled(tester), isFalse);

      await tester.tap(key('split-mode-equally'));
      await app.settle(2);
      expect(key('split-left'), findsNothing);
      expect(find.text('AED 30.00 each'), findsOneWidget);
      expect(saveEnabled(tester), isTrue);
      await tester.tap(key('split-save'));
      await app.settle(8);
      final g = (await app.real(
        () => app.container.read(repositoryProvider).splitGroups(),
      )).firstWhere((g) => g.id == ali.id);
      expect(g.expenses.firstWhere((x) => x.title == 'Taxi').shares, isNull);
    });
    await shutDown(tester);
  });
}
