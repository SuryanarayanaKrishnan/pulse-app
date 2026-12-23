import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/ai/ai_providers.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/recurring/subscriptions_list.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';
import '../../support/quick_actions.dart';
import '../journeys/journey_kit.dart';

/// #634 end to end: a subscription paid in rupees, asked about in the real
/// Ask Pulse sheet over a real (in-memory) database. With home currency INR
/// the answer's sentence, its rows and its row details read ₹ and match the
/// Subscriptions screen; with home currency AED both read the same AED
/// figure. The model is a fake that fails if asked, so the answer comes
/// from the rules and the real records. Synthetic data.
void main() {
  Future<void> seed(Journey j) async {
    final c = j.app.container;
    final repo = c.read(repositoryProvider);
    final card = await j.app.real(
      () => repo.addCard(catalogId: 'adcb-365-cashback', last4: '4321'),
    );
    // ₹649 on the 5th of each month, four months running.
    for (final (i, m) in [(1, 9), (2, 10), (3, 11), (4, 12)].indexed) {
      await j.app.real(
        () => j.app.db!
            .into(j.app.db!.transactions)
            .insert(
              TransactionsCompanion.insert(
                id: 'nf-$i',
                accountId: card.id,
                amountMinor: 64900,
                currency: const Value('INR'),
                direction: 'debit',
                categoryId: const Value('entertainment'),
                merchantRaw: const Value('Netflix'),
                merchantNormalized: const Value('Netflix'),
                postedAt: dubai(2026, m.$2, 5, 10),
                source: 'manual',
                reviewed: const Value(true),
              ),
            ),
      );
    }
    invalidateLedgerIn(c);
    await j.settle(4);
  }

  Future<void> setHome(Journey j, HomeCurrency h) async {
    await j.app.real(
      () => j.app.container.read(homeCurrencyProvider.notifier).set(h),
    );
    invalidateLedgerIn(j.app.container);
    await j.settle(4);
  }

  String screenText(WidgetTester t) => [
    for (final e in find.byType(RichText).evaluate())
      (e.widget as RichText).text.toPlainText(),
  ].join('\n');

  Future<void> ask(Journey j, String q) async {
    await j.tester.enterText(find.byKey(const Key('assistant_input')), q);
    await j.tester.pump();
    await j.tester.tap(find.byKey(const Key('assistant_send')));
    await j.settle(16);
  }

  for (final home in HomeCurrency.values) {
    testWidgets('Ask Pulse subscriptions in ${home.code} match the '
        'Subscriptions screen', (tester) async {
      final j = await Journey.open(
        tester,
        overrides: [
          assistantAccessProvider.overrideWithValue(AssistantAccess.ready),
          aiLocalModelProvider.overrideWithValue(FakeLocalModel()),
        ],
      );
      await qaGuard(j.app, () async {
        if (home == HomeCurrency.inr) await setHome(j, home);
        await seed(j);
        final int minor;
        if (home == HomeCurrency.inr) {
          minor = 64900;
        } else {
          final book = await j.app.real(
            () => j.app.container.read(priceBookProvider.future),
          );
          minor = (64900 * book.fxTo('INR', 'AED')!).round();
        }
        final wholeOnScreen = Money.fmt(
          minor / 100,
          home.code,
          decimals: false,
        );

        // The Subscriptions screen.
        await j.app.go('/recurring?view=subs');
        expect(find.byType(SubscriptionsList), findsOneWidget);
        expect(
          find.textContaining(wholeOnScreen),
          findsWidgets,
          reason: j.app.visibleText.join(' | '),
        );

        // Ask Pulse.
        await j.app.go('/wealth');
        await tapQuickAction(tester, 'assistant_button');
        await j.settle(4);
        expect(find.byKey(const Key('assistant_input')), findsOneWidget);
        await ask(j, 'what are my subscriptions');
        final text = screenText(tester);
        // The exact amount, in the home currency, as Ask writes amounts.
        final exact = home == HomeCurrency.inr
            ? '₹649'
            : 'AED ${(minor / 100).toStringAsFixed(minor % 100 == 0 ? 0 : 2)}';
        // The answer card: its sentence and the row's detail.
        expect(
          text,
          contains('1 subscription, $exact a month'),
          reason: 'the sentence: $text',
        );
        expect(text, contains('$exact monthly'), reason: text);
        // Never the other currency's figure for the same subscription.
        final other = home == HomeCurrency.inr
            ? 'AED ${(minor / 100)}'
            : '₹649';
        expect(text, isNot(contains(other)), reason: text);
        expect(j.app.errors.drain(), isEmpty);
      });
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}
