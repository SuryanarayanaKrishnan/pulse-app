import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Flow;
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/card_util.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/cards/checkout_view.dart';
import 'package:pulse/features/transactions/paid_with.dart';
import 'package:pulse/features/transactions/tx_impact.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

import '../../flows/flow_harness.dart' show Flow, dubai;
import '../../qa/harness.dart';
import '../../support/quick_actions.dart';

/// A transfer is never offered a card or money back (#734). Synthetic only.
void main() {
  final card = CreditCard(
    id: 'c1',
    issuer: 'Example Bank',
    name: 'Flat',
    last4: '4242',
    network: CardNetwork.visa,
    gradient: const [Color(0xFF000000), Color(0xFF111111)],
    limit: 10000,
    balance: 0,
    dueDate: DateTime(2027),
    minDue: 0,
    rewardsLabel: 'Cashback',
    rewardPoints: 0,
    rewardValueAed: 0,
    categoryRates: const {},
    baseRate: 0.5,
  );

  test('no "AED 10.50 back" on a 2,100 transfer, by name or category', () {
    expect(cashbackLine(card, SpendCategory.other, 2100), 'AED 10.50 back');
    expect(
      cashbackLine(
        card,
        SpendCategory.other,
        2100,
        merchant: 'Bank transfer to India',
      ),
      isNull,
    );
    expect(cashbackLine(card, SpendCategory.family, 2100), isNull);
    expect(adviseCard([card], SpendCategory.family, amount: 2100), isNull);
    expect(
      preselectedPaidWith(
        [card],
        const [],
        SpendCategory.other,
        merchant: 'ATM withdrawal',
      ),
      isNull,
    );
    expect(preselectedPaidWith([card], const [], SpendCategory.dining), 'c1');
  });

  test('the payment page has no card line for a transfer', () {
    List<TxImpactKind> kinds(String merchant) => [
      for (final l in txImpactLines(
        Transaction(
          id: 't',
          merchant: merchant,
          amount: 2100,
          category: SpendCategory.other,
          date: DateTime(2026, 12, 5),
          source: TxSource.sms,
          cardId: 'c1',
          accountLabel: 'x',
        ),
        category: SpendCategory.other,
        card: card,
        now: DateTime(2026, 12, 6),
      ))
        l.kind,
    ];
    expect(kinds('Example Shop'), contains(TxImpactKind.card));
    expect(kinds('Bank transfer'), isNot(contains(TxImpactKind.card)));
  });

  test(
    'best card and Ask\'s source have no answer for sending money',
    () async {
      final f = await Flow.open(now: dubai(2026, 12, 5));
      final one = (await f.repo.cardCatalog()).first;
      await f.repo.addCard(catalogId: one.id, last4: '1234', limit: 5000);
      expect(await f.repo.bestCard(SpendCategory.groceries, 100), isNotEmpty);
      expect(await f.repo.bestCard(SpendCategory.family, 100), isEmpty);
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets('typed and said transfers offer no best card, at $scale', (
      tester,
    ) async {
      final prev = AppClock.source;
      AppClock.source = () => dubai(2026, 12, 5, 9);
      addTearDown(() => AppClock.source = prev);
      final mic = FakeVoiceRecognizer();
      final app = await launchApp(
        tester,
        data: QaData.empty,
        size: const Size(375 * 3, 667 * 3),
        textScale: scale,
        overrides: [voiceRecognizerProvider.overrideWithValue(mic)],
      );
      await qaGuard(app, () async {
        await app.real(() async {
          final repo = app.container.read(repositoryProvider);
          final one = (await repo.cardCatalog()).first;
          await repo.addCard(catalogId: one.id, last4: '1234', limit: 5000);
          await repo.addBankAccount(
            bank: 'Test Bank',
            name: 'Current',
            kind: BankAccountKind.current,
            balance: 5000,
          );
        });
        app.container
          ..invalidate(myCardsProvider)
          ..invalidate(bankAccountsProvider);
        await app.settle(8);
        await tapQuickAction(tester, 'quick_voice');
        await app.settle(6);
        mic.say('2100 bank transfer to India');
        await app.settle(8);
        expect(find.text('Where did it come from?'), findsOneWidget);
        expect(find.text('Best for this'), findsNothing);
        expect(find.textContaining(' back'), findsNothing);
        final bank = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('voice_account_'),
        );
        expect(bank, findsOneWidget);
        await tester.ensureVisible(bank);
        await app.settle(2);
        await tester.tap(bank);
        await app.settle(8);
        final tx = (await app.real(
          () => app.container.read(repositoryProvider).transactions(),
        )).single;
        expect(tx.amount, 2100);
        expect(tx.accountLabel, contains('Test Bank'));
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  }

  testWidgets('"Which card?" says a transfer is not a purchase', (
    tester,
  ) async {
    final app = await launchApp(tester, data: QaData.empty, location: '/cards');
    await qaGuard(app, () async {
      await app.real(() async {
        final repo = app.container.read(repositoryProvider);
        final one = (await repo.cardCatalog()).first;
        await repo.addCard(catalogId: one.id, last4: '1234', limit: 5000);
      });
      final ctx = tester.element(find.byType(Scaffold).last);
      showDialog<void>(
        context: ctx,
        builder: (_) =>
            const Material(child: SingleChildScrollView(child: CheckoutView())),
      );
      await app.settle(8);
      await tester.enterText(
        find.byKey(const Key('checkout_where')),
        'Bank transfer to India',
      );
      await app.settle(6);
      expect(find.byKey(const Key('checkout_not_purchase')), findsOneWidget);
    });
    await shutDown(tester);
  });
}
