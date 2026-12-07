import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/splits_util.dart';
import 'package:pulse/features/splits/quick_split.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// Fixing a split through the real screens (surya, 2026-12-07): open a
/// split from its group or from the payment, change it, add someone new,
/// or take it back.
void main() {
  Future<(QaApp, Transaction, SplitGroup)> open(WidgetTester tester) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    final repo = app.container.read(repositoryProvider);
    final (tx, g) = await app.real(() async {
      final tx = await repo.addManualTransaction(
        merchant: 'Dinner',
        amount: 120,
        category: SpendCategory.dining,
        date: dubai(2026, 12, 4, 20),
      );
      final ali = await addSplitPerson(repo, 'Ali');
      await splitHalfWith(repo, tx, ali);
      final g = (await repo.splitGroups()).single;
      return (tx, g);
    });
    invalidateLedgerIn(app.container);
    await app.settle();
    return (app, tx, g);
  }

  Future<List<SplitGroup>> groups(QaApp app) =>
      app.real(() => app.container.read(repositoryProvider).splitGroups());

  testWidgets('tap a split in its group, fix the amount, save', (tester) async {
    final (app, _, g) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/group/${g.id}');
      final e = g.expenses.single;
      await tester.tap(find.byKey(ValueKey('group-expense-${e.id}')));
      await app.settle();
      expect(find.text('Edit split'), findsOneWidget);
      expect(find.text('120.00'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('split-amount')), '90');
      await tester.tap(find.byKey(const Key('split-save')));
      await app.settle(8);
      expect(find.text('Edit split'), findsNothing);
      final after = (await groups(app)).single;
      expect(after.expenses.single.amount, 90.0);
      expect(groupBalances(after)['me'], 45.0);
      expect(find.text('Split updated'), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('add someone new to a split: Ali and Sara each owe 40', (
    tester,
  ) async {
    final (app, _, g) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/group/${g.id}');
      await tester.tap(
        find.byKey(ValueKey('group-expense-${g.expenses.single.id}')),
      );
      await app.settle();
      await tester.tap(find.byKey(const Key('split-add-person')));
      await app.settle(2);
      await tester.enterText(find.byKey(const Key('split-new-name')), 'Sara');
      await tester.tap(find.byKey(const Key('split-save')));
      await app.settle(8);
      final all = await groups(app);
      final people = {for (final (m, v) in peopleBalances(all)) m.name: v};
      expect(people, {'Ali': 40.0, 'Sara': 40.0});
      expect(all.firstWhere((x) => x.id == g.id).expenses, isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('remove a split from its group: nobody owes anything', (
    tester,
  ) async {
    final (app, _, g) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/group/${g.id}');
      await tester.tap(
        find.byKey(ValueKey('group-expense-${g.expenses.single.id}')),
      );
      await app.settle();
      await tester.tap(find.byKey(const Key('split-remove')));
      await app.settle(8);
      expect((await groups(app)).single.expenses, isEmpty);
      expect(find.textContaining('Split removed'), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('add people to a group by name', (tester) async {
    final (app, _, g) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/group/${g.id}');
      await tester.tap(find.text('Add people'));
      await app.settle(8);
      await tester.enterText(
        find.byKey(const Key('manual-member-name')),
        'Omar',
      );
      await app.settle(2);
      await tester.tap(find.text('Add 1 person').hitTestable());
      await app.settle(8);
      final after = (await groups(app)).single;
      expect(after.members.map((m) => m.name), ['You', 'Ali', 'Omar']);
    });
    await shutDown(tester);
  });

  testWidgets('from the payment: re-split with someone new', (tester) async {
    final (app, _, _) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/activity');
      await tester.tap(find.text('Dinner').first);
      await app.settle(8);
      final linked = find.byKey(const Key('tx_split_linked'));
      await tester.ensureVisible(linked);
      await tester.tap(linked);
      await app.settle();
      expect(find.text('Edit split'), findsOneWidget);
      // Wrong person: take it back, then split with Sara instead.
      await tester.tap(find.byKey(const Key('split-remove')));
      await app.settle(8);
      final someoneElse = find.byKey(const Key('split-with-new'));
      await tester.ensureVisible(someoneElse);
      await tester.tap(someoneElse);
      await app.settle(6);
      expect(
        find.byKey(const Key('split-new-name')),
        findsOneWidget,
        reason: 'Someone else goes straight to typing a name',
      );
      await tester.enterText(find.byKey(const Key('split-new-name')), 'Sara');
      await tester.tap(find.byKey(const Key('split-save')));
      await app.settle(8);
      final all = await groups(app);
      final people = {for (final (m, v) in peopleBalances(all)) m.name: v};
      expect(people, {'Sara': 60.0});
      expect(all.where((g) => g.name == 'Sara'), hasLength(1));
    });
    await shutDown(tester);
  });
}
