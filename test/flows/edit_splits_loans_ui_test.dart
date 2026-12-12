import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/splits/quick_split.dart';
import 'package:pulse/features/wallet/add_sheets.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// The user is boss of what the app keeps (surya, 2026-12-12): rename or
/// delete a split group, fix a person's name or take them out, take a split
/// back and Undo, and give a loan its rate, payment and dates.
void main() {
  Future<(QaApp, SplitGroup)> open(WidgetTester tester) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    final repo = app.container.read(repositoryProvider);
    final g = await app.real(() async {
      final tx = await repo.addManualTransaction(
        merchant: 'Dinner',
        amount: 120,
        category: SpendCategory.dining,
        date: dubai(2026, 12, 4, 20),
      );
      final ali = await addSplitPerson(repo, 'Ali');
      await splitHalfWith(repo, tx, ali);
      return (await repo.splitGroups()).single;
    });
    invalidateLedgerIn(app.container);
    await app.settle();
    return (app, g);
  }

  Future<List<SplitGroup>> groups(QaApp app) =>
      app.real(() => app.container.read(repositoryProvider).splitGroups());

  /// Presses the snackbar's Undo. The floating "+" sits over the snackbar on
  /// the tabs, so the action is run as the press would run it.
  Future<void> undo(QaApp app) async {
    final action = app.tester.widget<SnackBarAction>(
      find.byType(SnackBarAction),
    );
    await app.real(() async => action.onPressed());
    await app.settle(8);
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final f = find.byKey(Key(key));
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
  }

  testWidgets('rename a group and give it a new emoji', (tester) async {
    final (app, g) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/group/${g.id}');
      await tester.tap(find.byKey(const Key('group-edit')));
      await app.settle();
      await tester.enterText(find.byKey(const Key('edit-group-name')), 'Dubai');
      await tapKey(tester, 'edit-group-emoji-🎉');
      await app.settle(2);
      await tapKey(tester, 'edit-group-save');
      await app.settle(8);
      final after = (await groups(app)).single;
      expect(after.name, 'Dubai');
      expect(after.emoji, '🎉');
      expect(find.text('Dubai'), findsWidgets);
    });
    await shutDown(tester);
  });

  testWidgets('delete a group after a warning, then Undo brings it back', (
    tester,
  ) async {
    final (app, g) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/group/${g.id}');
      await tester.tap(find.byKey(const Key('group-edit')));
      await app.settle();
      await tapKey(tester, 'edit-group-delete');
      await app.settle(2);
      // Ali still owes for dinner, so the question says so.
      expect(find.textContaining('Not everyone is settled up'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirm_delete_group')));
      await app.settle(8);
      expect(await groups(app), isEmpty);
      expect(find.textContaining('deleted'), findsOneWidget);
      await undo(app);
      final back = (await groups(app)).single;
      expect(back.id, g.id);
      expect(back.expenses.single.amount, 120.0);
    });
    await shutDown(tester);
  });

  testWidgets('rename a person; someone who owes cannot be removed', (
    tester,
  ) async {
    final (app, g) = await open(tester);
    final ali = g.members.firstWhere((m) => m.id != 'me');
    await qaGuard(app, () async {
      await app.go('/group/${g.id}');
      await tapKey(tester, 'group-member-${ali.id}');
      await app.settle();
      await tester.enterText(
        find.byKey(const Key('edit-member-name')),
        'Ali H',
      );
      await tapKey(tester, 'edit-member-save');
      await app.settle(8);
      expect(
        (await groups(app)).single.members.map((m) => m.name),
        contains('Ali H'),
      );

      await tapKey(tester, 'group-member-${ali.id}');
      await app.settle();
      await tapKey(tester, 'edit-member-remove');
      await app.settle(2);
      await tester.tap(find.byKey(const Key('confirm_remove_member')));
      await app.settle(8);
      expect(find.byKey(const Key('edit-member-error')), findsOneWidget);
      expect(find.textContaining('not settled up'), findsOneWidget);
      expect((await groups(app)).single.members, hasLength(2));
    });
    await shutDown(tester);
  });

  testWidgets('someone in nothing is removed from the group', (tester) async {
    final (app, g) = await open(tester);
    await app.real(
      () =>
          app.container.read(repositoryProvider).addMember(g.id, name: 'Omar'),
    );
    invalidateLedgerIn(app.container);
    await app.settle();
    final omar = (await groups(app)).single.members.last;
    expect(omar.name, 'Omar');
    await qaGuard(app, () async {
      await app.go('/group/${g.id}');
      await tapKey(tester, 'group-member-${omar.id}');
      await app.settle();
      await tapKey(tester, 'edit-member-remove');
      await app.settle(2);
      await tester.tap(find.byKey(const Key('confirm_remove_member')));
      await app.settle(8);
      expect(
        (await groups(app)).single.members.map((m) => m.name),
        isNot(contains('Omar')),
      );
    });
    await shutDown(tester);
  });

  testWidgets('take a split back, then Undo puts it back', (tester) async {
    final (app, g) = await open(tester);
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
      await undo(app);
      final back = (await groups(app)).single.expenses.single;
      expect(back.id, g.expenses.single.id);
      expect(back.amount, 120.0);
    });
    await shutDown(tester);
  });

  group('loan terms', () {
    Future<QaApp> launch(WidgetTester tester) async {
      final prev = AppClock.source;
      AppClock.source = () => dubai(2026, 12, 5, 9);
      addTearDown(() => AppClock.source = prev);
      return launchApp(tester, data: QaData.empty, location: '/home');
    }

    BuildContext ctx(WidgetTester tester) =>
        tester.element(find.byType(Scaffold).first);

    testWidgets('add a loan with its type, lender, rate and payment', (
      tester,
    ) async {
      final app = await launch(tester);
      await qaGuard(app, () async {
        showPulseSheet<void>(
          ctx(tester),
          builder: (_) => const AddAssetSheet(),
        );
        await app.settle();
        await tester.tap(find.text('Loan or debt'));
        await app.settle(2);
        expect(find.byKey(const Key('loan_terms')), findsNothing);
        await tester.enterText(
          find.widgetWithText(TextField, 'Amount owed'),
          '40000',
        );
        await tapKey(tester, 'add_loan_terms');
        await app.settle(2);
        await tapKey(tester, 'loan_kind_auto');
        await tester.enterText(find.byKey(const Key('loan_lender')), 'ADCB');
        await tester.enterText(
          find.byKey(const Key('loan_principal')),
          '60,000',
        );
        await tester.enterText(find.byKey(const Key('loan_rate')), '3.5');
        await tester.enterText(find.byKey(const Key('loan_monthly')), '1250');
        await app.settle(2);
        final add = find.text('Add');
        await tester.ensureVisible(add);
        await tester.tap(add);
        await app.settle(8);

        final repo = app.container.read(repositoryProvider);
        final loan = (await app.real(repo.assets))
            .singleWhere((a) => a.kind == AssetKind.liability);
        expect(loan.value, 40000);
        final d = (await app.real(() => repo.loanDetails(loan.id)))!;
        expect(d.kind, LoanKind.auto);
        expect(d.lender, 'ADCB');
        expect(d.principal, 60000);
        expect(d.interestRatePct, 3.5);
        expect(d.monthlyPayment, 1250);
      });
      await shutDown(tester);
    });

    testWidgets('a rate that is not a number is caught before saving', (
      tester,
    ) async {
      final app = await launch(tester);
      await qaGuard(app, () async {
        showPulseSheet<void>(
          ctx(tester),
          builder: (_) => const AddAssetSheet(),
        );
        await app.settle();
        await tester.tap(find.text('Loan or debt'));
        await app.settle(2);
        await tester.enterText(
          find.widgetWithText(TextField, 'Amount owed'),
          '1000',
        );
        await tapKey(tester, 'add_loan_terms');
        await app.settle(2);
        await tester.enterText(find.byKey(const Key('loan_rate')), '450');
        await app.settle(2);
        final add = find.text('Add');
        await tester.ensureVisible(add);
        await tester.tap(add);
        await app.settle(8);
        expect(find.textContaining('percentage'), findsOneWidget);
        final repo = app.container.read(repositoryProvider);
        expect(
          (await app.real(repo.assets))
              .where((a) => a.kind == AssetKind.liability),
          isEmpty,
        );
      });
      await shutDown(tester);
    });

    testWidgets('edit a loan: its terms load and changes save', (tester) async {
      final app = await launch(tester);
      final repo = app.container.read(repositoryProvider);
      final loan = await app.real(() async {
        final a = await repo.addAsset(
          name: 'Home loan',
          kind: AssetKind.liability,
          value: 900000,
        );
        await repo.saveLoanDetails(
          a.id,
          LoanDetails(
            kind: LoanKind.mortgage,
            lender: 'ENBD',
            interestRatePct: 4.25,
            monthlyPayment: 6000,
            endDate: DateTime(2045, 1, 1),
          ),
        );
        return a;
      });
      await qaGuard(app, () async {
        showPulseSheet<void>(ctx(tester), builder: (_) => EditAssetSheet(loan));
        await app.settle(8);
        expect(find.byKey(const Key('loan_terms')), findsOneWidget);
        expect(find.text('ENBD'), findsOneWidget);
        expect(find.text('4.25'), findsOneWidget);
        await tester.enterText(find.byKey(const Key('loan_rate')), '3.99');
        await tester.enterText(find.byKey(const Key('loan_lender')), 'FAB');
        await app.settle(2);
        await tapKey(tester, 'edit_asset_save');
        await app.settle(8);
        final d = (await app.real(() => repo.loanDetails(loan.id)))!;
        expect(d.kind, LoanKind.mortgage);
        expect(d.lender, 'FAB');
        expect(d.interestRatePct, closeTo(3.99, 1e-9));
        expect(d.monthlyPayment, 6000);
        expect(d.endDate, DateTime(2045, 1, 1));
      });
      await shutDown(tester);
    });
  });
}
