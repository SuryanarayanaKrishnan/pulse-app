import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart'
    show iosCaptureProvider, kvStoreProvider;
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/review/review_state.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// Review must always be findable on Home. In build 4f2a905 it lived inside
/// the rotating Today slot, so whenever automatic capture setup or a bill due
/// took that slot, payments waiting for a look had no door on Home at all.
/// This drives the real screens over the real on-device database: captured
/// bank payments wait, Today is busy with capture setup, and Home still shows
/// "N to review", which opens the list.
void main() {
  setUp(() {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 7, 19);
    addTearDown(() => AppClock.source = prev);
  });

  /// Captured bank payments start unreviewed, exactly as the capture
  /// pipeline writes them ([Transactions.reviewed] defaults to false).
  Future<QaApp> launchWithCaptures(
    WidgetTester tester,
    List<(String, int)> captures,
  ) => launchApp(
    tester,
    data: QaData.empty,
    // An iPhone with automatic capture not set up yet: Today's one slot shows
    // "Turn on auto-capture", as it did on surya's phone.
    // Setup was skipped (the first-run list has its own test), so Today
    // falls through to "Turn on auto-capture".
    overrides: [
      iosCaptureProvider.overrideWithValue(true),
      kvStoreProvider.overrideWithValue(
        MemoryKvStore()
          ..data['setup.skipped'] =
              'voice,walletTaps,bankTexts,salary,budget,cards,history',
      ),
    ],
    seed: (db) async {
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: 'enbd',
              type: 'credit_card',
              name: 'Skywards Infinite',
              institution: const Value('Emirates NBD'),
            ),
          );
      var h = 9;
      for (final (merchant, minor) in captures) {
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                id: 'sms-$h',
                accountId: 'enbd',
                amountMinor: minor,
                direction: 'debit',
                merchantRaw: Value(merchant),
                merchantNormalized: Value(merchant),
                postedAt: dubai(2026, 12, 7, h++),
                source: 'sms',
                sources: const Value('["sms"]'),
              ),
            );
      }
    },
  );

  testWidgets(
    'Home shows "N to review" even while Today is busy, and it opens the list',
    (tester) async {
      final app = await launchWithCaptures(tester, [
        ('CARREFOUR', 12000),
        ('ZXQ TRADING LLC', 4500),
      ]);
      await qaGuard(app, () async {
        final n = await app.container.read(reviewInboxProvider.future);
        expect(n, isNotEmpty, reason: 'new bank texts wait for a look');

        final row = find.byKey(const ValueKey('review-card-home'));
        expect(row, findsOneWidget, reason: 'Home: ${app.visibleText}');
        expect(find.text('${n.length} to review'), findsOneWidget);

        // It sits near the top, clear of the floating Ask/Add buttons:
        // visible without scrolling on an iPhone.
        final viewH =
            tester.view.physicalSize.height / tester.view.devicePixelRatio;
        expect(tester.getBottomLeft(row).dy, lessThan(viewH * 0.6));
        final list = find.byType(Scrollable).first;
        double scrolled() =>
            tester.state<ScrollableState>(list).position.pixels;
        // Where Review sits in the list, whatever is scrolled.
        final rowTop = tester.getTopLeft(row).dy + scrolled();

        // Today's one slot is taken by something else (capture setup on a
        // fresh phone), which is exactly when Review used to disappear.
        // Ask Pulse's own row on Home (#498) puts Today further down, so
        // scroll it into view (Home's list builds lazily).
        await tester.scrollUntilVisible(
          find.byKey(const Key('today_slot')),
          200,
          scrollable: list,
        );
        await app.settle(2);
        expect(find.byKey(const Key('today_slot')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('today_slot')),
            matching: find.byKey(const Key('auto_capture_card')),
          ),
          findsOneWidget,
          reason: 'Today is taken by capture setup',
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('today_slot')),
            matching: find.byKey(const ValueKey('review-card-home')),
          ),
          findsNothing,
          reason: 'review is its own row, not one of the rotating cards',
        );
        // Above Today, so a busy Today card never pushes it down.
        expect(
          rowTop,
          lessThan(
            tester.getTopLeft(find.byKey(const Key('auto_capture_card'))).dy +
                scrolled(),
          ),
        );

        await tester.scrollUntilVisible(row, -200, scrollable: list);
        await app.settle(2);
        await tester.tap(row);
        await app.settle(8);
        expect(find.text('${n.length} to check'), findsOneWidget);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    },
  );

  testWidgets('with nothing waiting the row stays, saying so', (tester) async {
    final app = await launchWithCaptures(tester, [('CARREFOUR', 12000)]);
    await qaGuard(app, () async {
      final items = await app.container.read(reviewInboxProvider.future);
      final repo = app.container.read(repositoryProvider);
      await app.real(() async {
        final txs = await repo.transactions();
        await repo.setReviewed([for (final t in txs) t.id], true);
      });
      expect(items, isNotEmpty);
      invalidateLedgerIn(app.container);
      app.container.invalidate(reviewInboxProvider);
      await app.settle(8);
      expect(find.byKey(const ValueKey('review-card-home')), findsOneWidget);
      expect(find.text('Nothing to review'), findsOneWidget);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });
}
