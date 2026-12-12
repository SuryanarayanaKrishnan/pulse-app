import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/splits_util.dart';
import 'package:pulse/features/splits/quick_split.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// "The diff should be calculated right when only one option is left"
/// (issue #217, build 40, a group after adding a split). By amount or by %,
/// once everyone but one has a share, the last one is filled in with the
/// rest (total, or 100%, minus the others) and follows as the others
/// change. The person can still type their own value there.
void main() {
  /// A fresh ledger with Ali and Omar to split with. Returns Ali's group.
  Future<(QaApp, SplitGroup)> open(WidgetTester tester) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 7, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    final repo = app.container.read(repositoryProvider);
    await app.real(() async {
      await addSplitPerson(repo, 'Ali');
      await addSplitPerson(repo, 'Omar');
    });
    invalidateLedgerIn(app.container);
    await app.settle();
    final groups = await app.real(() => repo.splitGroups());
    return (app, groups.firstWhere((g) => g.name == 'Ali'));
  }

  Future<List<SplitGroup>> groups(QaApp app) =>
      app.real(() => app.container.read(repositoryProvider).splitGroups());

  Finder share(String name) => find.byKey(ValueKey('split-share-$name'));
  String shareOfField(WidgetTester t, String name) =>
      t.widget<TextField>(share(name)).controller!.text;
  String left(WidgetTester t) =>
      t.widget<Text>(find.byKey(const Key('split-left'))).data!;

  /// Framework errors (build, layout, setState), not the test plugins'.
  List<String> errors(QaApp app) => [
    for (final e in app.errors.drain())
      if (!e.contains('MissingPluginException')) e,
  ];

  Future<void> type(QaApp app, Finder f, String text) async {
    await app.tester.ensureVisible(f);
    await app.tester.enterText(f, text);
    await app.settle(1);
  }

  testWidgets('by amount: the last share is the rest and follows the others', (
    tester,
  ) async {
    final (app, _) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/splits');
      await tester.tap(find.byKey(const Key('splits-add-expense')));
      await app.settle();
      await tester.enterText(find.byKey(const Key('split-title')), 'Brunch');
      await tester.enterText(find.byKey(const Key('split-amount')), '300');
      await tester.tap(find.byKey(const ValueKey('split-between-Ali')));
      await tester.tap(find.byKey(const ValueKey('split-between-Omar')));
      await app.settle(2);
      await tester.tap(find.byKey(const ValueKey('split-mode-amounts')));
      await app.settle(2);

      // Two still open: nothing is guessed.
      await type(app, share('You'), '150');
      expect(shareOfField(tester, 'Ali'), isEmpty);
      expect(shareOfField(tester, 'Omar'), isEmpty);
      expect(left(tester), 'AED 150.00 still to share out.');

      // One left: Omar gets the rest.
      await type(app, share('Ali'), '100');
      expect(shareOfField(tester, 'Omar'), '50.00');
      expect(left(tester), 'Adds up.');

      // It follows the others, and the total.
      await type(app, share('You'), '120');
      expect(shareOfField(tester, 'Omar'), '80.00');
      await type(app, find.byKey(const Key('split-amount')), '400');
      expect(shareOfField(tester, 'Omar'), '180.00');
      expect(left(tester), 'Adds up.');

      // More than the total: no negative share, the line says why.
      await type(app, share('Ali'), '300');
      expect(shareOfField(tester, 'Omar'), isEmpty);
      expect(left(tester), 'Shares are AED 20.00 more than the total.');
      await type(app, share('Ali'), '100');
      expect(shareOfField(tester, 'Omar'), '180.00');

      // The person can type their own value for the last one; it stays.
      await type(app, share('Omar'), '100');
      expect(shareOfField(tester, 'Omar'), '100');
      expect(left(tester), 'AED 80.00 still to share out.');
      await type(app, share('You'), '200');
      expect(shareOfField(tester, 'Omar'), '100');
      expect(left(tester), 'Adds up.');

      await tester.ensureVisible(find.byKey(const Key('split-save')));
      await tester.tap(find.byKey(const Key('split-save')));
      await app.settle(8);
      final g = (await groups(app))
          .firstWhere((g) => g.expenses.any((x) => x.title == 'Brunch'));
      final e = g.expenses.firstWhere((x) => x.title == 'Brunch');
      String id(String name) => g.members.firstWhere((m) => m.name == name).id;
      expect(e.shares, {'me': 200.0, id('Ali'): 100.0, id('Omar'): 100.0});
      expect(errors(app), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('by %: the last share is 100% minus the others', (tester) async {
    final (app, _) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/splits');
      await tester.tap(find.byKey(const Key('splits-add-expense')));
      await app.settle();
      await tester.enterText(find.byKey(const Key('split-title')), 'Taxi');
      await tester.enterText(find.byKey(const Key('split-amount')), '100');
      await tester.tap(find.byKey(const ValueKey('split-between-Ali')));
      await tester.tap(find.byKey(const ValueKey('split-between-Omar')));
      await app.settle(2);
      await tester.tap(find.byKey(const ValueKey('split-mode-percent')));
      await app.settle(2);

      await type(app, share('Ali'), '20');
      expect(shareOfField(tester, 'You'), isEmpty);
      await type(app, share('Omar'), '30');
      expect(shareOfField(tester, 'You'), '50');
      expect(left(tester), 'Adds up.');
      await type(app, share('Ali'), '33.33');
      await type(app, share('Omar'), '33.33');
      expect(shareOfField(tester, 'You'), '33.34');
      expect(left(tester), 'Adds up.');

      // Back to by amount: the rest is worked out in AED instead.
      await tester.tap(find.byKey(const ValueKey('split-mode-amounts')));
      await app.settle(2);
      await type(app, share('Ali'), '25');
      await type(app, share('Omar'), '25');
      expect(shareOfField(tester, 'You'), '50.00');

      // Someone taken off: the one left is worked out again.
      await tester.tap(find.byKey(const ValueKey('split-between-Omar')));
      await app.settle(2);
      expect(shareOfField(tester, 'You'), '75.00');
      expect(errors(app), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('in a group, someone else paid, two people: one share fills '
      'the other', (tester) async {
    final (app, ali) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/group/${ali.id}');
      await tester.tap(find.byKey(const Key('group-add-expense')));
      await app.settle();
      await tester.tap(find.byKey(const Key('group-add-new')));
      await app.settle();
      await tester.enterText(find.byKey(const Key('split-title')), 'Groceries');
      await tester.enterText(find.byKey(const Key('split-amount')), '90');
      await app.settle(1);
      await tester.ensureVisible(
        find.byKey(const ValueKey('split-mode-amounts')),
      );
      await tester.tap(find.byKey(const ValueKey('split-mode-amounts')));
      await app.settle(2);
      await type(app, share('Ali'), '60');
      expect(shareOfField(tester, 'You'), '30.00');
      await tester.ensureVisible(find.byKey(const Key('split-save')));
      await tester.tap(find.byKey(const Key('split-save')));
      await app.settle(8);
      final g = (await groups(app)).firstWhere((g) => g.id == ali.id);
      final e = g.expenses.firstWhere((x) => x.title == 'Groceries');
      expect(shareOf(e, 'me'), 30.0);
      expect(g.member(e.paidBy)!.name, 'Ali');
      expect(errors(app), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('editing a split by amount: the last share follows the others', (
    tester,
  ) async {
    final (app, ali) = await open(tester);
    await qaGuard(app, () async {
      final aliId = ali.members.firstWhere((m) => m.id != 'me').id;
      final repo = app.container.read(repositoryProvider);
      await app.real(
        () => repo.addSplitExpense(
          ali.id,
          SplitExpense(
            id: 'lunch',
            title: 'Lunch',
            paidBy: 'me',
            amount: 100,
            participants: ['me', aliId],
            shares: {'me': 70, aliId: 30},
            date: dubai(2026, 12, 6, 13),
          ),
        ),
      );
      invalidateLedgerIn(app.container);
      await app.settle();
      await app.go('/group/${ali.id}');
      await tester.tap(find.byKey(const ValueKey('group-expense-lunch')));
      await app.settle();
      expect(find.text('Edit split'), findsOneWidget);
      // Opens as saved.
      expect(shareOfField(tester, 'You'), '70.00');
      expect(shareOfField(tester, 'Ali'), '30.00');

      await type(app, share('You'), '40');
      expect(shareOfField(tester, 'Ali'), '60.00');
      await type(app, find.byKey(const Key('split-amount')), '120');
      expect(shareOfField(tester, 'Ali'), '80.00');
      expect(left(tester), 'Adds up.');

      await tester.ensureVisible(find.byKey(const Key('split-save')));
      await tester.tap(find.byKey(const Key('split-save')));
      await app.settle(8);
      final g = (await groups(app)).firstWhere((g) => g.id == ali.id);
      final e = g.expenses.firstWhere((x) => x.id == 'lunch');
      expect(e.amount, 120.0);
      expect(e.shares, {'me': 40.0, aliId: 80.0});
      expect(errors(app), isEmpty);
    });
    await shutDown(tester);
  });
}
