import 'dart:io';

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

  testWidgets('the first split ever, from a payment: asks who with', (
    tester,
  ) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    await qaGuard(app, () async {
      final repo = app.container.read(repositoryProvider);
      await app.real(() async {
        await repo.addManualTransaction(
          merchant: 'Dinner',
          amount: 120,
          category: SpendCategory.dining,
          date: dubai(2026, 12, 4, 20),
        );
      });
      invalidateLedgerIn(app.container);
      await app.settle();
      await app.go('/activity');
      await tester.tap(find.text('Dinner').first);
      await app.settle(8);
      final split = find.byKey(const Key('split-with-new'));
      await tester.ensureVisible(split);
      await tester.tap(split);
      await app.settle(6);
      expect(find.byKey(const Key('group-person')), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('split with several people from different groups, by amount, '
      'then fix the shares', (tester) async {
    final (app, _, _) = await open(tester);
    await qaGuard(app, () async {
      final repo = app.container.read(repositoryProvider);
      await app.real(() => addSplitPerson(repo, 'Omar'));
      invalidateLedgerIn(app.container);
      await app.settle();
      await app.go('/splits');
      await tester.tap(find.byKey(const Key('splits-add-expense')));
      await app.settle();
      await tester.enterText(find.byKey(const Key('split-title')), 'Brunch');
      await tester.enterText(find.byKey(const Key('split-amount')), '300');
      await tester.tap(find.byKey(const ValueKey('split-between-Ali')));
      await tester.tap(find.byKey(const ValueKey('split-between-Omar')));
      await app.settle(2);
      expect(find.text('AED 100.00 each'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('split-mode-amounts')));
      await app.settle(2);
      await tester.enterText(
        find.byKey(const ValueKey('split-share-You')),
        '150',
      );
      await tester.enterText(
        find.byKey(const ValueKey('split-share-Ali')),
        '100',
      );
      await app.settle(2);
      // One left: Omar's share is filled in with the rest (#217).
      expect(find.text('50.00'), findsOneWidget);
      expect(find.text('Adds up.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('split-share-Omar')),
        '50',
      );
      await app.settle(2);
      expect(find.text('Adds up.'), findsOneWidget);
      final save = find.byKey(const Key('split-save'));
      await tester.tap(save);
      await app.settle(8);
      var all = await groups(app);
      final brunchGroup = all.firstWhere((g) => g.name == 'Ali & Omar');
      final e = brunchGroup.expenses.single;
      expect(shareOf(e, 'me'), 150.0);
      // Ali's dinner half (60) + brunch 100; Omar 50.
      var people = {for (final (m, v) in peopleBalances(all)) m.name: v};
      expect(people, {'Ali': 160.0, 'Omar': 50.0});

      // Fix it later: by percent, 50/25/25.
      await app.go('/group/${brunchGroup.id}');
      await tester.tap(find.byKey(ValueKey('group-expense-${e.id}')));
      await app.settle();
      expect(find.text('Edit split'), findsOneWidget);
      expect(find.text('150.00'), findsOneWidget, reason: 'shares come back');
      await tester.tap(find.byKey(const ValueKey('split-mode-percent')));
      await app.settle(2);
      await tester.enterText(
        find.byKey(const ValueKey('split-share-You')),
        '50',
      );
      await tester.enterText(
        find.byKey(const ValueKey('split-share-Ali')),
        '25',
      );
      await tester.enterText(
        find.byKey(const ValueKey('split-share-Omar')),
        '25',
      );
      await app.settle(2);
      await tester.ensureVisible(save);
      await tester.tap(save);
      await app.settle(8);
      all = await groups(app);
      people = {for (final (m, v) in peopleBalances(all)) m.name: v};
      expect(people, {'Ali': 135.0, 'Omar': 75.0});
    });
    await shutDown(tester);
  });

  testWidgets('inside a group, Add offers my payments and someone else paid', (
    tester,
  ) async {
    final (app, _, g) = await open(tester);
    await qaGuard(app, () async {
      final repo = app.container.read(repositoryProvider);
      final taxi = await app.real(
        () => repo.addManualTransaction(
          merchant: 'Careem',
          amount: 48,
          category: SpendCategory.transport,
          date: dubai(2026, 12, 5, 8),
        ),
      );
      invalidateLedgerIn(app.container);
      await app.settle();
      await app.go('/group/${g.id}');
      await tester.tap(find.byKey(const Key('group-add-expense')));
      await app.settle();
      expect(find.text('One of my payments'), findsOneWidget);
      expect(find.text('Someone else paid'), findsOneWidget);
      await shot(tester, 'group-add-choice');

      // My payment: picked from the list, newest first, amount filled in.
      await tester.tap(find.byKey(const Key('group-add-from-payments')));
      await app.settle();
      expect(find.byKey(ValueKey('split-tx-${taxi.id}')), findsOneWidget);
      await shot(tester, 'group-pick-payment');
      await tester.tap(find.byKey(ValueKey('split-tx-${taxi.id}')));
      await app.settle();
      expect(find.text('48.00'), findsOneWidget);
      await shot(tester, 'group-payment-split');
      await tester.tap(find.byKey(const Key('split-save')));
      await app.settle(8);
      var group = (await groups(app)).single;
      final e = group.expenses.firstWhere((x) => x.title == 'Careem');
      expect(e.transactionId, taxi.id);
      expect(e.paidBy, 'me');

      // Someone else paid: Ali is the payer to start with.
      Navigator.of(tester.element(find.byType(ListView).last)).maybePop();
      await app.settle(4);
      await app.go('/group/${g.id}');
      await tester.tap(find.byKey(const Key('group-add-expense')));
      await app.settle();
      await tester.tap(find.byKey(const Key('group-add-new')));
      await app.settle();
      await tester.enterText(find.byKey(const Key('split-title')), 'Groceries');
      await tester.enterText(find.byKey(const Key('split-amount')), '90');
      await app.settle(2);
      await shot(tester, 'group-someone-else-paid');
      await tester.tap(find.byKey(const Key('split-save')));
      await app.settle(8);
      group = (await groups(app)).single;
      final gro = group.expenses.firstWhere((x) => x.title == 'Groceries');
      expect(group.member(gro.paidBy)!.name, 'Ali');
      expect(shareOf(gro, 'me'), 45.0);
    });
    await shutDown(tester);
  });
}

/// Screenshots for review, only when SHOTS is set.
Future<void> shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['SHOTS'];
  if (dir == null) return;
  await expectLater(
    find.byType(MaterialApp).first,
    matchesGoldenFile('$dir/$name.png'),
  );
}
