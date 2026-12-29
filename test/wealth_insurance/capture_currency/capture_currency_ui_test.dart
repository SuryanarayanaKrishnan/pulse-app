import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';
import '../../support/quick_actions.dart';

/// #580 through the real screens: with INR at home, saying "spent 500 on
/// lunch" records ₹500 with no form, and an Apple Pay Shortcut link with no
/// currency books rupees. With AED at home the same words record AED, as
/// before. The microphone is a fake that "hears" the words. Synthetic data.
void main() {
  final at = dubai(2026, 12, 20, 9);

  Future<(QaApp, FakeVoiceRecognizer)> open(
    WidgetTester tester,
    HomeCurrency home,
  ) async {
    final prev = AppClock.source;
    AppClock.source = () => at;
    addTearDown(() => AppClock.source = prev);
    final mic = FakeVoiceRecognizer();
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      overrides: [voiceRecognizerProvider.overrideWithValue(mic)],
    );
    await app.real(
      () => app.container.read(homeCurrencyProvider.notifier).set(home),
    );
    await app.settle(2);
    return (app, mic);
  }

  Future<List<String>> ledger(QaApp app) async {
    final db = app.db!;
    final rows = await app.real(
      () =>
          (db.select(db.transactions)
                ..where((t) => t.deletedAt.isNull())
                ..orderBy([(t) => OrderingTerm.asc(t.postedAt)]))
              .get(),
    );
    return [for (final TxRow r in rows) '${r.currency} ${r.amountMinor}'];
  }

  Future<void> say(QaApp app, FakeVoiceRecognizer mic, String words) async {
    await openQuickActions(app.tester);
    await tapQuickAction(app.tester, 'quick_voice');
    await app.settle(6);
    expect(find.byKey(const Key('voice_listening')), findsOneWidget);
    mic.say(words);
    await app.settle(8);
  }

  testWidgets('INR at home: "spent 500 on lunch" is recorded as ₹500', (
    tester,
  ) async {
    final (app, mic) = await open(tester, HomeCurrency.inr);
    await qaGuard(app, () async {
      await say(app, mic, 'spent 500 on lunch');
      expect(
        find.byKey(const Key('voice_recorded')),
        findsOneWidget,
        reason: 'a rupee amount saves straight away, no form',
      );
      expect(await ledger(app), ['INR 50000']);
    });
    await shutDown(tester);
  });

  testWidgets('INR at home: "500 rupees at chai point" is recorded too', (
    tester,
  ) async {
    final (app, mic) = await open(tester, HomeCurrency.inr);
    await qaGuard(app, () async {
      await say(app, mic, '500 rupees at chai point');
      expect(find.byKey(const Key('voice_recorded')), findsOneWidget);
      expect(await ledger(app), ['INR 50000']);
    });
    await shutDown(tester);
  });

  // #633 (owner, Dec 23): a payment said in dirhams is kept in dirhams.
  testWidgets('INR at home: dirhams said are saved as AED', (tester) async {
    final (app, mic) = await open(tester, HomeCurrency.inr);
    await qaGuard(app, () async {
      await say(app, mic, '50 dirhams at carrefour');
      expect(find.byKey(const Key('voice_check')), findsNothing);
      expect(find.byKey(const Key('voice_recorded')), findsOneWidget);
      expect(await ledger(app), ['AED 5000']);
    });
    await shutDown(tester);
  });

  testWidgets('AED at home: "spent 50 on lunch" is AED 50, as before', (
    tester,
  ) async {
    final (app, mic) = await open(tester, HomeCurrency.aed);
    await qaGuard(app, () async {
      await say(app, mic, 'spent 50 on lunch');
      expect(find.byKey(const Key('voice_recorded')), findsOneWidget);
      expect(await ledger(app), ['AED 5000']);
    });
    await shutDown(tester);
  });

  testWidgets('INR at home: a Shortcut link with no currency books INR', (
    tester,
  ) async {
    final (app, _) = await open(tester, HomeCurrency.inr);
    await qaGuard(app, () async {
      final ts = at.millisecondsSinceEpoch ~/ 1000;
      await app.go('/apple-ingest?amount=500&merchant=Chai%20Point&ts=$ts');
      await app.settle(10);
      // A link asks before it saves, and asks in rupees.
      expect(await ledger(app), isEmpty);
      expect(find.textContaining('₹500'), findsOneWidget);
      await tester.tap(find.byKey(const Key('apple_ingest_add')));
      await app.settle(10);
      expect(await ledger(app), ['INR 50000']);
      // The same link opened and added again is still one payment.
      await app.go('/home');
      await app.go('/apple-ingest?amount=500&merchant=Chai%20Point&ts=$ts');
      await app.settle(10);
      final again = find.byKey(const Key('apple_ingest_add'));
      if (again.evaluate().isNotEmpty) await tester.tap(again);
      await app.settle(10);
      expect(await ledger(app), ['INR 50000']);
    });
    await shutDown(tester);
  });

  testWidgets('AED at home: a Shortcut link with no currency books AED', (
    tester,
  ) async {
    final (app, _) = await open(tester, HomeCurrency.aed);
    await qaGuard(app, () async {
      final ts = at.millisecondsSinceEpoch ~/ 1000;
      await app.go('/apple-ingest?amount=45&merchant=Cafe&ts=$ts');
      await app.settle(10);
      expect(await ledger(app), isEmpty);
      expect(find.textContaining('AED 45'), findsOneWidget);
      await tester.tap(find.byKey(const Key('apple_ingest_add')));
      await app.settle(10);
      expect(await ledger(app), ['AED 4500']);
    });
    await shutDown(tester);
  });
}
