import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart' show WidgetRef;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/goals/goal_sheet.dart';
import 'package:pulse/features/reports/reports_screen.dart';
import 'package:pulse/features/statements/statement_actions.dart';
import 'package:pulse/features/statements/statements_screen.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// #729: Reports, "Where last month went", Goals and "Which card", where a
/// person meets them. Synthetic only, on the real on-device repository.
void main() {
  Future<QaApp> open(
    WidgetTester tester, {
    String location = '/home',
    int cards = 0,
    SessionController? session,
    double scale = 1,
  }) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 10, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: location,
      session: session,
      size: const Size(750, 1334),
      dpr: 2,
      textScale: scale,
    );
    final repo = app.container.read(repositoryProvider);
    await app.real(() async {
      for (final id in ['adcb-365-cashback', 'fab-cashback'].take(cards)) {
        await repo.addCard(catalogId: id, last4: '4321');
      }
      if (session == null) {
        await repo.addManualTransaction(
          merchant: 'Example Grocer',
          amount: 80,
          category: SpendCategory.groceries,
          date: dubai(2026, 12, 9, 18),
        );
      }
    });
    app.container
      ..invalidate(myCardsProvider)
      ..invalidate(transactionsProvider)
      ..invalidate(budgetProvider)
      ..invalidate(safeToSpendProvider);
    await app.settle(8);
    return app;
  }

  // The fake connectivity plugin has no "cancel".
  List<String> errors(QaApp app) => [
    for (final e in app.errors.drain())
      if (!e.contains('MissingPluginException')) e,
  ];

  for (final scale in [1.0, 2.0]) {
    testWidgets('Budget: Reports is one tap from the top, text x$scale', (
      tester,
    ) async {
      final app = await open(tester, location: '/budget', scale: scale);
      await qaGuard(app, () async {
        final chip = find.byKey(const Key('shortcut-reports'));
        expect(chip.hitTestable(), findsOneWidget, reason: 'no scrolling');
        await tester.tap(chip);
        await app.settle(8);
        expect(find.byType(ReportsScreen), findsOneWidget);
        expect(errors(app), isEmpty);
      });
      await shutDown(tester);
    });
  }

  testWidgets('a statement that brings payments in offers last month, on '
      'Statements and on Home, until it is opened', (tester) async {
    final app = await open(tester, location: '/statements');
    await qaGuard(app, () async {
      expect(find.byKey(const Key('last-month')), findsNothing);
      final screen = tester.element(find.byType(StatementsScreen));
      final ok = await app.real(
        () => importStatementBytes(
          screen,
          screen as WidgetRef,
          bytes: utf8.encode(
            'Example Bank - Card statement\nCard Number,XXXX8765\n\n'
            'Date,Description,Debit,Credit,Balance\n'
            '10/11/2026,CARREFOUR,300.00,,300.00\n'
            '12/11/2026,TALABAT,100.00,,400.00\n',
          ),
          filename: 'nov.csv',
        ),
      );
      expect(ok, isTrue);
      await app.settle(10);
      expect(find.text('Where last month went'), findsOneWidget);
      expect(find.textContaining('AED 400 in the 2 payments'), findsOneWidget);
      await app.go('/home');
      // The statement's card is new: Home asks about it first, as before.
      await tester.tap(find.text('Not now'));
      await app.settle(4);
      await tester.scrollUntilVisible(
        find.byKey(const Key('last-month-reports')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('last-month-reports')));
      await app.settle(2);
      await tester.tap(find.byKey(const Key('last-month-reports')));
      await app.settle(8);
      expect(find.byType(ReportsScreen), findsOneWidget);
      expect(find.text('November 2026'), findsOneWidget);
      await app.go('/statements');
      expect(find.byKey(const Key('last-month')), findsNothing);
      expect(errors(app), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('one card: no "Which card" on Home; two: it is there', (
    tester,
  ) async {
    for (final n in [1, 2]) {
      final app = await open(tester, cards: n);
      await qaGuard(app, () async {
        expect(app.container.read(myCardsProvider).value, hasLength(n));
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
        await app.settle(3);
        expect(
          find.byKey(const Key('which-card-row')),
          n == 1 ? findsNothing : findsOneWidget,
        );
      });
      await shutDown(tester);
    }
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('setup asks "Saving for something?", opens the goal sheet '
        'and does not count it as a step, text x$scale', (tester) async {
      final app = await open(
        tester,
        location: '/connect',
        scale: scale,
        session: SessionController(
          onboarded: true,
          requireSignIn: false,
          store: MemoryKvStore(),
        ),
      );
      await qaGuard(app, () async {
        String count() => tester
            .widget<Text>(
              find.byKey(const Key('setup-count'), skipOffstage: false),
            )
            .data!;
        final before = count();
        final row = find.byKey(const Key('setup-goal'));
        await tester.scrollUntilVisible(
          row,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(row);
        await app.settle(2);
        await tester.tap(row);
        await app.settle(8);
        expect(find.byType(GoalSheet), findsOneWidget);
        if (scale == 1) {
          await tester.enterText(find.byKey(const Key('goal_name')), 'Trip');
          await tester.enterText(find.byKey(const Key('goal_target')), '3000');
          await app.settle(2);
          final save = find.byKey(const Key('goal_save'));
          await tester.ensureVisible(save);
          await tester.tap(save);
          await app.settle(8);
          expect(find.byType(GoalSheet), findsNothing);
          expect(find.textContaining('Goal saved'), findsOneWidget);
          expect(
            app.container.read(goalsProvider).value!.single.record.name,
            'Trip',
          );
          expect(row, findsNothing);
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, 900),
          );
          await app.settle(2);
          expect(count(), before);
        }
        expect(errors(app), isEmpty);
      });
      await shutDown(tester);
    });
  }
}
