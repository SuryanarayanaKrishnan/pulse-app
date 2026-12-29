import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/core/engine/activity_kind.dart' show activityNet;
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/demo_seed.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/data/splits_util.dart' show myTotals;

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';

/// #583 through the real app, on the demo household (a believable Dubai
/// month: AED cards, AED payments, splits, goals, a salary) plus one payment
/// made in rupees today.
///
/// With home currency INR every total on the main routes reads in ₹ and
/// matches the sum of its parts; "AED" is left only on card figures, on
/// payments made in AED, and on each bank account's and split balance's own
/// figure (both are kept in AED). Then the same app with home AED shows no ₹
/// anywhere and the AED figures. Then 2x text in light and dark with INR
/// home: no overflow on any main route.

const _mainRoutes = [
  '/home',
  '/budget',
  '/cards',
  '/activity',
  '/splits',
  '/wealth',
  '/reports',
  '/settings',
];

const _moreRoutes = [
  '/recurring',
  '/goals',
  '/salary-plan',
  '/remittances',
  '/categories',
  '/review',
];

/// The rupee payment made today: ₹1,000 at a shop, on the first card.
const _inrMinor = 100000;
const _inrShop = 'Chai Point';

Future<PulseDatabase> _demo() async {
  final db = await openDemoHousehold(
    open: () => PulseDatabase(NativeDatabase.memory()),
    bundledCatalog: () async =>
        File('assets/catalog/cards.json').readAsStringSync(),
  );
  final card = await (db.select(
    db.accounts,
  )..where((a) => a.type.equals('credit_card'))).get();
  await db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          id: 'inr-today',
          accountId: card.first.id,
          amountMinor: _inrMinor,
          currency: const Value('INR'),
          direction: 'debit',
          categoryId: const Value('dining'),
          merchantRaw: const Value(_inrShop),
          merchantNormalized: const Value(_inrShop),
          // 09:00 Dubai today (the clock below is 09:30 on 10 Dec).
          postedAt: DateTime.utc(2026, 12, 10, 5),
          source: 'manual',
        ),
      );
  DemoGate.db = db;
  return db;
}

/// Widget types whose "AED" is a card figure, a payment or an account's own
/// balance, and so stays in AED (#581, #583).
const _aedTypes = {
  'TxTile', // a payment, in its own currency
  'CardGlanceSection', // card dues and rewards, in the card's currency
  'CardFaceStrip', // a card face
  'WalletStack', // card and account faces
  'AccountCardVisual', // a bank account face (its own AED balance)
};

/// Keys (or key prefixes) whose "AED" is a card figure or an AED-kept
/// balance.
const _aedKeys = {'cards_hero', 'review_earned', 'review_missed'};
const _aedKeyPrefixes = ['account-row-', 'person-', 'review_missed_'];

/// Split balances with one person stay in AED, the currency the shares were
/// agreed in.
final _personLine = RegExp(r'(^|: )\S.* owes you AED|^Owes you AED|^You owe ');

/// An open claim is paid back in the policy's own currency, like a policy's
/// premium, so its Upcoming line keeps that currency.
final _claimLine = RegExp(r'^Claim AED [\d,]+( for .+)?, ');

String _keyOf(Widget w) {
  final k = w.key;
  return k is ValueKey ? '${k.value}' : '';
}

/// Every text on screen with "AED" in it that is not one of the allowed
/// kinds, with the widgets above it, for the failure message.
List<String> _aedTotals(WidgetTester t) {
  final out = <String>[];
  for (final e in find.byType(RichText).evaluate()) {
    final text = (e.widget as RichText).text.toPlainText();
    if (!text.contains('AED')) continue;
    if (_personLine.hasMatch(text)) continue;
    if (_claimLine.hasMatch(text)) continue;
    var ok = false;
    final chain = <String>[];
    e.visitAncestorElements((a) {
      final w = a.widget;
      final type = w.runtimeType.toString();
      final key = _keyOf(w);
      if (_aedTypes.contains(type) ||
          _aedKeys.contains(key) ||
          _aedKeyPrefixes.any(key.startsWith)) {
        ok = true;
        return false;
      }
      // A Next up row for a card bill (card currency).
      if (type == '_NextUpRow') {
        final words = [
          for (final r
              in find
                  .descendant(
                    of: find.byElementPredicate((x) => x == a),
                    matching: find.byType(RichText),
                  )
                  .evaluate())
            (r.widget as RichText).text.toPlainText(),
        ];
        ok = words.any(
          (w) => w.startsWith('Card bill') || RegExp(r'^\d+ cards').hasMatch(w),
        );
        return false;
      }
      if (!type.startsWith('_') && chain.length < 6) chain.add(type);
      return true;
    });
    if (!ok) out.add('$text  <-  ${chain.join(' < ')}');
  }
  return out;
}

List<String> _rupees(WidgetTester t) => [
  for (final e in find.byType(RichText).evaluate())
    if ((e.widget as RichText).text.toPlainText().contains('₹'))
      (e.widget as RichText).text.toPlainText(),
];

/// The plain text of every RichText under [of].
List<String> _textsUnder(Finder of) => [
  for (final e
      in find.descendant(of: of, matching: find.byType(RichText)).evaluate())
    (e.widget as RichText).text.toPlainText(),
];

Future<QaApp> _launch(
  WidgetTester tester,
  HomeCurrency home, {
  Size size = const Size(1170, 3 * 5000),
  double textScale = 1,
  bool dark = false,
}) async {
  final kv = MemoryKvStore()
    ..data[HomeCurrencyController.storageKey] = home.code;
  final app = await launchApp(
    tester,
    data: QaData.empty,
    demo: _demo,
    size: size,
    textScale: textScale,
    dark: dark,
    overrides: [kvStoreProvider.overrideWithValue(kv)],
  );
  await app.settle(10);
  return app;
}

void main() {
  late DateTime Function() prevClock;
  setUp(() {
    prevClock = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 10, 9, 30);
  });
  tearDown(() => AppClock.source = prevClock);

  testWidgets('INR home: every total in ₹ and adding up, AED only on cards, '
      'AED payments and AED-kept balances', (tester) async {
    final app = await _launch(tester, HomeCurrency.inr);
    await qaGuard(app, () async {
      final c = app.container;
      expect(c.read(homeCurrencyProvider), HomeCurrency.inr);
      String inr(num v, {bool decimals = false, bool sign = false}) =>
          Money.fmt(v, 'INR', decimals: decimals, sign: sign);

      // No stray AED on any route.
      for (final r in [..._mainRoutes, ..._moreRoutes]) {
        await app.go(r);
        await app.settle(10);
        expect(_aedTotals(tester), isEmpty, reason: 'AED total on $r');
      }

      final b = await app.real(() => c.read(budgetProvider.future));
      final txs = await app.real(() => c.read(transactionsProvider.future));
      final book = await app.real(
        () async =>
            c.read(priceBookProvider).value ??
            (await c.read(priceBookProvider.future)),
      );
      final rate = book.fxTo('AED', 'INR')!;

      // Home: today's spending line, the top merchants, the budget tile.
      await app.go('/home');
      expect(
        find.text(
          'Spent today: ${inr(b.spentToday)}'
          '${b.paymentsToday > 1 ? ' across ${b.paymentsToday} payments' : ''}'
          // This demo month is over its budget, so Home says why it shows 0.
          ', already taken off. This month\'s budget is used up.',
        ),
        findsOneWidget,
        reason: _rupees(tester).join(' | '),
      );
      final top = b.topMerchants.first;
      expect(
        _textsUnder(find.byKey(Key('top_merchant_${top.merchant}'))),
        contains(inr(top.total)),
      );
      expect(
        _textsUnder(find.byKey(const Key('home_spent_why'))),
        contains(inr(b.spent)),
      );

      // Activity: the hero is the budget's total; each day's total is the
      // sum of that day's payments in rupees; the rupee payment reads as
      // made, an AED payment in AED.
      await app.go('/activity');
      expect(
        _textsUnder(find.byKey(const Key('activity_hero'))),
        contains(inr(b.spent)),
      );
      final headers = tester.widgetList(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == '_DayHeader'),
      );
      expect(headers, isNotEmpty);
      var checked = 0;
      for (final h in headers) {
        final net = activityNet((h as dynamic).txs as List<Transaction>);
        if (net.abs() < 0.005) continue;
        expect(
          _textsUnder(
            find.byKey(Key('activity_day_total_${(h as dynamic).label}')),
          ),
          [inr(net, decimals: true, sign: true)],
          reason: 'day ${(h as dynamic).label}',
        );
        checked++;
      }
      expect(checked, greaterThan(3));
      final rupeeRow = find.ancestor(
        of: find.text(_inrShop),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == 'TxTile',
        ),
      );
      expect(rupeeRow, findsOneWidget);
      expect(_textsUnder(rupeeRow), contains('-₹1,000.00'));
      final aedTx = txs.firstWhere(
        (t) => !t.isIncome && t.currency == 'AED' && t.foreign == null,
      );
      expect(
        find.text(Money.aed(aedTx.signed, sign: true)),
        findsWidgets,
        reason: 'an AED payment keeps AED',
      );

      // Reports: the month's spend is the same figure; card lines stay in
      // the cards' currency.
      await app.go('/reports');
      expect(find.text(inr(b.spent)), findsWidgets);
      final reviewEarned = find.byKey(const Key('review_earned'));
      if (reviewEarned.evaluate().isNotEmpty) {
        expect(
          _textsUnder(reviewEarned).any((t) => t.startsWith('AED ')),
          isTrue,
        );
      }

      // Splits: the total across everyone in rupees at the rate.
      await app.go('/splits');
      final groups = await app.real(() => c.read(splitGroupsProvider.future));
      final (owed, owe) = myTotals(groups);
      expect(
        _textsUnder(find.byKey(const Key('splits_hero'))),
        containsAll([
          inr((owed - owe).abs() * rate),
          '${inr(owed * rate)} owed to you · ${inr(owe * rate)} you owe',
        ]),
      );

      // Recurring: committed this month, in rupees, paid plus still to come.
      await app.go('/recurring');
      final month = await app.real(() => c.read(recurringMonthProvider.future));
      expect(month.committedMinor, month.paidMinor + month.leftMinor);
      expect(find.text(inr(month.committedMinor / 100)), findsWidgets);
      expect(
        find.text(
          '${inr(month.paidMinor / 100)} paid · '
          '${inr(month.leftMinor / 100)} still to come',
        ),
        findsOneWidget,
      );

      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('AED home: the same app shows no ₹ and the AED figures', (
    tester,
  ) async {
    final app = await _launch(tester, HomeCurrency.aed);
    await qaGuard(app, () async {
      final c = app.container;
      expect(c.read(homeCurrencyProvider), HomeCurrency.aed);
      // The only ₹ is what the rupee payment, kept in rupees, was paid
      // (#633: a payment typed in ₹ shows its AED figure and "Paid ₹..."
      // beside it); every amount reads in AED.
      final paidNote = 'Paid ${Money.fmt(_inrMinor / 100, 'INR')}';
      for (final r in [..._mainRoutes, ..._moreRoutes]) {
        await app.go(r);
        await app.settle(10);
        expect(
          _rupees(tester).where((t) => !t.endsWith(paidNote)),
          isEmpty,
          reason: '₹ on $r',
        );
      }
      final b = await app.real(() => c.read(budgetProvider.future));
      await app.go('/activity');
      expect(
        _textsUnder(find.byKey(const Key('activity_hero'))),
        contains(Money.aed(b.spent, decimals: false)),
      );
      final headers = tester.widgetList(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == '_DayHeader'),
      );
      for (final h in headers) {
        final net = activityNet((h as dynamic).txs as List<Transaction>);
        if (net.abs() < 0.005) continue;
        expect(
          _textsUnder(
            find.byKey(Key('activity_day_total_${(h as dynamic).label}')),
          ),
          [Money.aed(net, sign: true)],
        );
      }
      // The rupee payment reads at its AED figure, as before #583.
      final rupeeRow = find.ancestor(
        of: find.text(_inrShop),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == 'TxTile',
        ),
      );
      final txs = await app.real(() => c.read(transactionsProvider.future));
      final inrTx = txs.firstWhere((t) => t.id == 'inr-today');
      expect(inrTx.currency, 'AED');
      expect(_textsUnder(rupeeRow), contains(Money.aed(inrTx.signed)));
      expect(_textsUnder(rupeeRow).where((t) => t.contains('₹')), [
        endsWith(paidNote),
      ]);
      await app.go('/home');
      expect(
        _textsUnder(find.byKey(const Key('home_spent_why'))),
        contains(Money.aed(b.spent, decimals: false)),
      );
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  for (final dark in [false, true]) {
    testWidgets('INR home at 2x text, ${dark ? 'dark' : 'light'}: no '
        'overflow on the main routes', (tester) async {
      final app = await _launch(
        tester,
        HomeCurrency.inr,
        size: const Size(1170, 2532),
        textScale: 2,
        dark: dark,
      );
      await qaGuard(app, () async {
        final problems = <String>[];
        for (final r in [..._mainRoutes, '/recurring', '/goals']) {
          await app.go(r);
          await app.settle(10);
          // Down the whole page, so every section is laid out at 2x.
          final scrollables = find.byType(Scrollable);
          for (var i = 0; i < 12; i++) {
            if (scrollables.evaluate().isEmpty) break;
            await tester.drag(
              scrollables.first,
              const Offset(0, -700),
              warnIfMissed: false,
            );
            await app.settle(2);
          }
          for (final e in app.errors.drain()) {
            problems.add('$r: $e');
          }
        }
        expect(problems, isEmpty, reason: problems.join('\n'));
      });
      await shutDown(tester);
    });
  }
}
