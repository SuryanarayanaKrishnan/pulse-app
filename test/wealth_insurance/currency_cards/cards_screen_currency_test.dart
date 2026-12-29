import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/fee_providers.dart' show feePrefsKey;
import 'package:pulse/data/home_currency_providers.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';
import 'card_fixtures.dart';

/// #581 end to end through the real Cards tab: an Indian card's cashback cap
/// and annual fee read in rupees, a UAE card's in dirhams, with the home
/// currency AED and again with INR (the card figures never follow it).
void main() {
  final now = dubai(2026, 12, 20, 9);
  final today = toDubaiDate(now);
  final feeDay = today.addDays(30);

  Future<void> seed(dynamic db) async {
    await insertInrCatalogCard(db, currencyInCatalog: false);
    await insertAedCatalogCard(db);
    await insertOwnedCard(
      db,
      accountId: 'acct-in',
      catalogId: 'test-in-cashback',
      last4: '4321',
      currency: 'INR',
    );
    await insertOwnedCard(
      db,
      accountId: 'acct-ae',
      catalogId: 'test-ae-cashback',
      last4: '8765',
    );
    // ₹14,000 and AED 100 (billed about ₹2,352.94) of groceries on the
    // Indian card; AED 6,000 and ₹1,000 (about AED 42.50) on the UAE card.
    for (final (acct, minor, ccy, day) in [
      ('acct-in', 1400000, 'INR', 5),
      ('acct-in', 10000, 'AED', 6),
      ('acct-ae', 600000, 'AED', 7),
      ('acct-ae', 100000, 'INR', 8),
    ]) {
      await insertSpend(
        db,
        accountId: acct,
        minor: minor,
        currency: ccy,
        at: dubai(2026, 12, day),
      );
    }
    await db.putSetting(
      feePrefsKey,
      jsonEncode({
        'dates': {'acct-in': feeDay.toIso(), 'acct-ae': feeDay.toIso()},
        'sent': <String>[],
      }),
    );
  }

  String feeDate() =>
      '${feeDay.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][feeDay.month - 1]}';

  Future<void> expectCardFigures(WidgetTester tester, QaApp app) async {
    final text = app.visibleText.join('\n');
    // Cashback this cycle and room left before the cap, per card, in the
    // card's own currency.
    for (final line in [
      '₹818 back',
      '₹182 left before the groceries cap',
      'AED 242 back',
      'AED 58 left before the groceries cap',
    ]) {
      expect(find.text(line), findsOneWidget, reason: text);
    }
    // The UAE card's face: its cap room in dirhams.
    expect(find.textContaining('AED 58 cap left'), findsWidgets);
    expect(find.textContaining('₹818 back').evaluate(), isNotEmpty);
    // Fees coming up: the Indian card's waiver in rupees (Indian grouping).
    final fees = find.byKey(const Key('fee_watch'));
    await tester.scrollUntilVisible(
      fees,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await app.settle(2);
    expect(
      find.text('₹1,83,647 more spend waives ₹500 · ${feeDate()}'),
      findsOneWidget,
      reason: app.visibleText.join('\n'),
    );
    expect(
      find.text('AED 43,958 more spend waives AED 300 · ${feeDate()}'),
      findsOneWidget,
    );
    expect(find.textContaining('AED 500'), findsNothing);
  }

  for (final home in HomeCurrency.values) {
    testWidgets('Cards shows each card in its billing currency '
        '(home currency ${home.code})', (tester) async {
      final prev = AppClock.source;
      AppClock.source = () => now;
      addTearDown(() => AppClock.source = prev);
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/cards',
        seed: seed,
        overrides: [kvStoreProvider.overrideWithValue(MemoryKvStore())],
      );
      await qaGuard(app, () async {
        // Picked as Settings does.
        await tester.runAsync(
          () => app.container.read(homeCurrencyProvider.notifier).set(home),
        );
        await app.settle(4);
        expect(app.container.read(homeCurrencyProvider), home);
        await expectCardFigures(tester, app);

        // The Indian card's own page: the annual fee and its waiver ring in
        // rupees.
        final row = find.text('₹818 back');
        await tester.scrollUntilVisible(
          row.hitTestable(),
          -150,
          scrollable: find.byType(Scrollable).first,
        );
        await app.settle(2);
        if (row.hitTestable().evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            row.hitTestable(),
            150,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await tester.tap(find.text('₹818 back'));
        await app.settle(8);
        final fee = find.text('₹500 a year');
        await tester.scrollUntilVisible(
          fee,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await app.settle(2);
        expect(fee, findsOneWidget);
        expect(
          find.textContaining('₹16,353 of ₹2,00,000'),
          findsOneWidget,
          reason: app.visibleText.join('\n'),
        );
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  }
}
