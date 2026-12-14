import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show BottomSheet;
import 'package:pulse/core/engine/recurring_plan.dart' show RecChoice;
import 'package:pulse/core/engine/subscriptions.dart';
import 'package:pulse/core/widgets/merchant_mark.dart';
import 'package:pulse/data/everything_found_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/features/onboarding/everything_found_screen.dart';
import 'package:pulse/features/onboarding/found_cards.dart';
import 'package:pulse/features/transactions/recategorise_sheet.dart';
import 'package:pulse/features/transactions/tx_detail_sheet.dart';

import '../../qa/harness.dart';
import 'found_fixture.dart';

/// Synthetic only. The "Everything found" screen on a month of history.
Future<QaApp> _open(
  WidgetTester tester, {
  List<Transaction>? txs,
  List<SubItem>? renewals,
  String location = '/everything-found',
  double textScale = 1,
}) => launchApp(
  tester,
  data: QaData.empty,
  location: location,
  size: const Size(393, 2600),
  dpr: 1,
  textScale: textScale,
  overrides: [
    transactionsProvider.overrideWith((ref) async => txs ?? foundFixture()),
    recurringTodayProvider.overrideWithValue(foundToday),
    foundRenewalsProvider.overrideWith((ref) async => renewals ?? const []),
  ],
);

Finder _inRow(String id, Finder f) =>
    find.descendant(of: find.byKey(Key('found-row-$id')), matching: f);

void main() {
  testWidgets('groups by week with totals, category counts and the '
      'reassurance line', (tester) async {
    final app = await _open(tester);
    await qaGuard(app, () async {
      expect(find.text('Everything found'), findsOneWidget);
      expect(find.text('13 payments in the last 30 days'), findsOneWidget);
      expect(
        find.text('You can change or remove anything here.'),
        findsOneWidget,
      );
      for (final w in ['This week', 'Last week', '2 weeks ago']) {
        expect(find.text(w), findsOneWidget, reason: w);
      }
      // This week (Mon 7 to Sat 12 Dec): 312.40 + 64 + 219 + 145 + 28.50.
      expect(find.byKey(const Key('week-total-2026-12-07')), findsOneWidget);
      expect(find.text('AED 769'), findsOneWidget);
      // Last week's groceries: Spinneys and Carrefour.
      expect(
        find.descendant(
          of: find.byKey(const Key('week-2026-11-30')),
          matching: find.text('Groceries · 2 payments'),
        ),
        findsOneWidget,
      );
      // Older than 30 days is never listed.
      expect(find.text('Old shop'), findsNothing);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('a deduped payment shows every source that saw it', (
    tester,
  ) async {
    final app = await _open(tester);
    await qaGuard(app, () async {
      for (final label in ['Email', 'SMS', 'Wallet']) {
        expect(_inRow('carrefour-1', find.text(label)), findsOneWidget);
      }
      // Every row leads with the merchant's initials, never colour alone.
      expect(
        _inRow('carrefour-1', find.byType(MerchantMark)),
        findsOneWidget,
      );
      expect(_inRow('carrefour-1', find.text('C')), findsOneWidget);
      expect(find.byKey(const Key('found-deduped')), findsOneWidget);
      expect(_inRow('netflix-1', find.text('Statement')), findsOneWidget);
      await tester.dragUntilVisible(
        find.byKey(const Key('found-row-starbucks-1')),
        find.byKey(const Key('found-list')),
        const Offset(0, -300),
      );
      await app.settle(1);
      expect(_inRow('amazon-1', find.text('Import')), findsOneWidget);
      expect(_inRow('starbucks-1', find.text('Manual')), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('where you spent most: the top three merchants', (tester) async {
    final app = await _open(tester);
    await qaGuard(app, () async {
      final top = find.byKey(const Key('found-top'));
      expect(top, findsOneWidget);
      for (final m in ['DEWA', 'Carrefour', 'Noon']) {
        expect(
          find.descendant(of: top, matching: find.byKey(Key('top-$m'))),
          findsOneWidget,
          reason: m,
        );
      }
      expect(
        find.descendant(of: top, matching: find.text('AED 500')),
        findsOneWidget,
        reason: 'both Carrefour payments add up',
      );
    });
    await shutDown(tester);
  });

  testWidgets('needs a look: unsure entries first, biggest first, each with '
      'answers', (tester) async {
    final app = await _open(tester);
    await qaGuard(app, () async {
      final section = find.byKey(const Key('found-needs-a-look'));
      expect(section, findsOneWidget);
      expect(find.text('Needs a look · 2'), findsOneWidget);
      final noon = tester.getTopLeft(find.byKey(const Key('answer-noon-1')));
      final pos = tester.getTopLeft(find.byKey(const Key('answer-pos-1')));
      expect(noon.dy, lessThan(pos.dy), reason: 'AED 219 before AED 145');
      // A guess can be confirmed; an uncategorised one cannot.
      expect(find.byKey(const Key('answer-ok-noon-1')), findsOneWidget);
      expect(find.byKey(const Key('answer-ok-pos-1')), findsNothing);
      expect(find.byKey(const Key('answer-groceries-pos-1')), findsOneWidget);
      expect(find.byKey(const Key('answer-more-pos-1')), findsOneWidget);
      expect(find.text('Tell us what it was'), findsNWidgets(2));
    });
    await shutDown(tester);
  });

  testWidgets('needs a look shows three, then all on request', (tester) async {
    final many = [
      for (var i = 0; i < 5; i++)
        foundTx(
          'u$i',
          'Shop $i',
          100.0 + i,
          SpendCategory.other,
          1,
          reviewed: false,
          confidence: 0.2,
        ),
    ];
    final app = await _open(tester, txs: many);
    await qaGuard(app, () async {
      expect(find.byType(AnswerCard), findsNWidgets(3));
      await tester.tap(find.byKey(const Key('found-needs-all')));
      await app.settle(2);
      expect(find.byType(AnswerCard), findsNWidgets(5));
      // Disclosure goes both ways, so the queue can be folded back.
      expect(find.text('Show fewer'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('found-needs-all')));
      await app.settle(2);
      await tester.tap(find.byKey(const Key('found-needs-all')));
      await app.settle(2);
      expect(find.byType(AnswerCard), findsNWidgets(3));
    });
    await shutDown(tester);
  });

  testWidgets('tapping a row opens the payment sheet (edit, delete)', (
    tester,
  ) async {
    final app = await _open(tester);
    await qaGuard(app, () async {
      await tester.tap(find.byKey(const Key('found-row-dewa-1')));
      await app.settle(4);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(TxDetailSheet), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('renewals: Keep it confirms, How to cancel shows the hint', (
    tester,
  ) async {
    final app = await _open(tester, renewals: foundRenewals());
    await qaGuard(app, () async {
      expect(find.byKey(const Key('found-renewals')), findsOneWidget);
      expect(find.text('Renewing in the next 7 days'), findsOneWidget);
      expect(find.text('Renews tomorrow · Monthly'), findsOneWidget);
      // Netflix is already kept: no second Keep it.
      expect(find.byKey(const Key('renewal-kept-netflix')), findsOneWidget);
      expect(find.byKey(const Key('renewal-keep-netflix')), findsNothing);

      expect(find.byKey(const Key('renewal-hint-spotify')), findsNothing);
      await tester.tap(find.byKey(const Key('renewal-cancel-spotify')));
      await app.settle(2);
      expect(
        find.text(
          'To stop it, cancel with Spotify in its app or website. '
          'Pulse marks it stopped once the charges end.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('renewal-keep-spotify')));
      await app.settle(4);
      final choices = await app.real(
        () => app.container.read(recurringChoicesProvider.future),
      );
      expect(choices['spotify'], RecChoice.confirmed);
    });
    await shutDown(tester);
  });

  testWidgets('nothing found: a calm empty state, Continue still works', (
    tester,
  ) async {
    final app = await _open(tester, txs: const []);
    await qaGuard(app, () async {
      expect(find.byKey(const Key('found-empty')), findsOneWidget);
      expect(find.byKey(const Key('found-needs-a-look')), findsNothing);
      await tester.tap(find.byKey(const Key('found-continue')));
      await app.settle(6);
      expect(find.byType(EverythingFoundScreen), findsNothing);
    });
    await shutDown(tester);
  });

  testWidgets('a statement for last month still shows (60-day fallback)', (
    tester,
  ) async {
    final app = await _open(
      tester,
      txs: [
        foundTx('a', 'Lulu', 80, SpendCategory.groceries, 40),
        foundTx('b', 'Adnoc', 90, SpendCategory.transport, 50),
      ],
    );
    await qaGuard(app, () async {
      expect(find.text('2 payments in the last 60 days'), findsOneWidget);
      expect(find.text('Lulu'), findsWidgets);
    });
    await shutDown(tester);
  });

  testWidgets('large text on a small phone: nothing overflows', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/everything-found',
      size: const Size(375, 667),
      dpr: 1,
      textScale: 1.6,
      overrides: [
        transactionsProvider.overrideWith((ref) async => foundFixture()),
        recurringTodayProvider.overrideWithValue(foundToday),
        foundRenewalsProvider.overrideWith((ref) async => foundRenewals()),
      ],
    );
    await qaGuard(app, () async {
      // Delight before homework (#430): top merchants, then needs-a-look.
      for (final k in ['found-top', 'found-needs-a-look', 'found-renewals']) {
        await tester.dragUntilVisible(
          find.byKey(Key(k)),
          find.byKey(const Key('found-list')),
          const Offset(0, -150),
        );
        await app.settle(1);
      }
      expect(tester.takeException(), isNull);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('answer card: the recategorise flow, remembered for the '
      'merchant, marks it looked at', (tester) async {
    final when = DateTime.now().subtract(const Duration(days: 2));
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/everything-found',
      size: const Size(393, 1600),
      dpr: 1,
      seed: (PulseDatabase db) async {
        await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                id: 'acct-1',
                type: 'credit_card',
                name: 'Test card',
              ),
            );
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                id: 'pos-9',
                accountId: 'acct-1',
                amountMinor: 14500,
                direction: 'debit',
                merchantRaw: const Value('POS 4471 AL QUOZ'),
                merchantNormalized: const Value('POS 4471 AL QUOZ'),
                postedAt: when,
                source: 'sms',
                sources: const Value('["sms","statement"]'),
              ),
            );
      },
    );
    await qaGuard(app, () async {
      expect(find.byKey(const Key('answer-pos-9')), findsOneWidget);
      // The stored provenance reaches the screen: both sources, one entry.
      expect(_inRow('pos-9', find.text('SMS')), findsOneWidget);
      expect(_inRow('pos-9', find.text('Statement')), findsOneWidget);

      await tester.tap(find.byKey(const Key('answer-groceries-pos-9')));
      await app.settle(4);
      // The existing "how far should it reach?" sheet.
      expect(find.byType(RecategoriseSheet), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('scope-future')));
      await app.settle(1);
      await tester.tap(find.text('Apply'));
      await app.settle(8);

      final txs = await app.real(
        () => app.container.read(repositoryProvider).transactions(),
      );
      final tx = txs.firstWhere((t) => t.id == 'pos-9');
      expect(tx.category.id, 'groceries');
      expect(tx.reviewed, isTrue);
      expect(tx.sources, ['sms', 'statement']);
      expect(find.byKey(const Key('answer-pos-9')), findsNothing);
      expect(find.byKey(const Key('found-needs-a-look')), findsNothing);
    });
    await shutDown(tester);
  });
}
