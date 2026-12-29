import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/ai/ai_providers.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

import '../../qa/harness.dart';
import '../../support/quick_actions.dart';
import '../journeys/journey_kit.dart';

/// #633 end to end through the real screens, over a real (in-memory)
/// ledger: a typed payment starts in the home currency and switches between
/// AED and INR with one tap. It is kept in the currency it was paid in,
/// shown so on its row, and counted in the home currency at today's rate in
/// every total. A rupee payment on an AED card keeps the rupees and shows
/// the AED the card is likely to charge. Editing switches the currency and
/// the totals follow. Saying or asking "spent 500 rupees at ..." keeps the
/// rupees too. Each journey runs at 1x and 2x text. Synthetic data only.
void main() {
  Future<Journey> open(
    WidgetTester tester,
    HomeCurrency home, {
    double scale = 1,
    FakeVoiceRecognizer? mic,
    bool ask = false,
  }) async {
    final j = await Journey.open(
      tester,
      textScale: scale,
      overrides: [
        if (mic != null) voiceRecognizerProvider.overrideWithValue(mic),
        if (ask) ...[
          assistantAccessProvider.overrideWithValue(AssistantAccess.ready),
          // Fails if asked: the answer comes from the rules.
          aiLocalModelProvider.overrideWithValue(FakeLocalModel()),
        ],
      ],
    );
    await j.app.real(
      () => j.app.container.read(homeCurrencyProvider.notifier).set(home),
    );
    // A December Dining budget: ₹10,000, or AED 1,000.
    await j.app.real(
      () => j.app.db!
          .into(j.app.db!.budgets)
          .insert(
            BudgetsCompanion.insert(
              id: 'b-dining',
              categoryId: 'dining',
              month: '2026-12-01',
              limitMinor: home == HomeCurrency.inr ? 1000000 : 100000,
            ),
          ),
    );
    invalidateLedgerIn(j.app.container);
    await j.settle(4);
    return j;
  }

  Future<List<TxRow>> rows(Journey j) => j.app.real(
    () =>
        (j.app.db!.select(j.app.db!.transactions)
              ..where((t) => t.deletedAt.isNull())
              ..orderBy([(t) => OrderingTerm.asc(t.postedAt)]))
            .get(),
  );

  Future<List<String>> ledger(Journey j) async => [
    for (final r in await rows(j))
      '${r.currency} ${r.amountMinor} ${r.merchantNormalized}',
  ];

  Future<PriceBook> book(Journey j) => j.app.real(
    () => (j.app.container.read(repositoryProvider) as LocalPulseRepository)
        .fxBook(),
  );

  Future<BudgetOverview> overview(Journey j) => j.app.real(
    () => j.app.container.read(repositoryProvider).budgetOverview(),
  );

  Future<List<Transaction>> txs(Journey j) =>
      j.app.real(() => j.app.container.read(repositoryProvider).transactions());

  /// Taps [f] after bringing it into view.
  Future<void> tap(Journey j, Finder f) async {
    expect(f, findsOneWidget, reason: j.app.visibleText.join(' | '));
    await j.tester.ensureVisible(f);
    await j.settle(2);
    await j.tester.tap(f, warnIfMissed: false);
    await j.settle(4);
  }

  /// The Budget hero's "X spent of Y" in [ccy], as the screen writes it.
  Future<void> expectBudgetHero(Journey j, String ccy) async {
    await j.app.go('/budget');
    final o = await overview(j);
    String m(num v) => Money.fmt(v, ccy, decimals: false);
    expect(
      find.textContaining('${m(o.spent)} spent of ${m(o.planned)}'),
      findsOneWidget,
      reason: j.app.visibleText.join(' | '),
    );
  }

  /// Opens Add a payment from the "+" on Budget and fills it in.
  Future<void> openAdd(Journey j, String merchant, String amount) async {
    await j.app.go('/budget');
    await tapQuickAction(j.tester, 'quick_add_manual');
    await j.settle(6);
    expect(find.text('Add a payment'), findsOneWidget);
    await j.tester.enterText(
      find.byKey(const Key('manual_merchant')),
      merchant,
    );
    await j.tester.enterText(find.byKey(const Key('manual_amount')), amount);
    await j.settle(2);
  }

  Future<void> saveAdd(Journey j) async {
    await j.tester.tap(find.text('Save').last);
    await j.settle(10);
    expect(find.text('Add a payment'), findsNothing);
  }

  /// The currency switch shows [code] picked.
  void expectPicked(String prefix, String code) {
    final picked = isPicked(prefix, code);
    expect(picked, isTrue, reason: '$prefix should show $code picked');
  }

  for (final scale in [1.0, 2.0]) {
    final x = '${scale.toStringAsFixed(0)}x text';

    testWidgets('INR home: an AED payment stays AED on its row and counts in '
        '₹; editing switches it to ₹ and the totals follow ($x)', (
      tester,
    ) async {
      final j = await open(tester, HomeCurrency.inr, scale: scale);
      await qaGuard(j.app, () async {
        final b = await book(j);
        final aedToInr = b.fxTo('AED', 'INR')!;

        await openAdd(j, 'Example Diner', '40');
        // Starts in the home currency.
        expectPicked('manual_currency', 'INR');
        expect(find.byKey(const Key('manual_fx_line')), findsNothing);
        expect(find.byKey(const Key('manual_split')), findsOneWidget);
        // One tap to AED: the totals figure shows before saving.
        await tap(j, find.byKey(const Key('manual_currency_AED')));
        expectPicked('manual_currency', 'AED');
        expect(
          find.text(
            'About ${Money.fmt(40 * aedToInr, 'INR')} in your totals at '
            'today\'s rate.',
          ),
          findsOneWidget,
          reason: j.app.visibleText.join(' | '),
        );
        // Splits are kept in the home currency: not offered here.
        expect(find.byKey(const Key('manual_split')), findsNothing);
        await saveAdd(j);

        // Kept as AED 40.00.
        expect(await ledger(j), ['AED 4000 Example Diner']);
        final t = (await txs(j)).single;
        expect(t.shownCurrency, 'AED');
        expect(t.shownAmount, 40);
        expect(t.homeAmount, closeTo(40 * aedToInr, 0.01));
        // Counted in ₹ at today's rate, on the Budget screen too.
        final o = await overview(j);
        expect(o.spent, closeTo(40 * aedToInr, 0.01));
        await expectBudgetHero(j, 'INR');

        // Its row reads AED 40.00, nothing in rupees.
        await j.app.go('/activity');
        expect(
          find.textContaining('AED 40.00'),
          findsOneWidget,
          reason: j.app.visibleText.join(' | '),
        );
        expect(find.textContaining('Paid '), findsNothing);

        // Edit: starts as AED 40, one tap to ₹, a new amount.
        await tap(j, find.text('Example Diner'));
        await tap(j, find.byKey(const Key('tx_edit')));
        expect(find.text('Edit payment'), findsOneWidget);
        expectPicked('tx_edit_currency', 'AED');
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('tx_edit_amount')))
              .controller!
              .text,
          '40',
        );
        await tap(j, find.byKey(const Key('tx_edit_currency_INR')));
        expect(
          find.text('Charged as AED 40.00. A new amount here is in INR.'),
          findsOneWidget,
        );
        await tester.enterText(find.byKey(const Key('tx_edit_amount')), '3500');
        await j.settle(2);
        await tap(j, find.byKey(const Key('tx_edit_save')));

        expect(await ledger(j), ['INR 350000 Example Diner']);
        final after = (await txs(j)).single;
        expect(after.shownCurrency, 'INR');
        expect(after.shownAmount, 3500);
        expect(after.edited, isTrue);
        expect((await overview(j)).spent, 3500);
        await expectBudgetHero(j, 'INR');
        await j.app.go('/activity');
        // The row (and its day's total, in ₹ too).
        expect(find.textContaining('₹3,500.00'), findsWidgets);
        expect(find.textContaining('AED 40.00'), findsNothing);

        // A tap on the switch alone is not an edit: it shows the payment's
        // own figure in AED, and saving that changes nothing.
        await tap(j, find.text('Example Diner'));
        await tap(j, find.byKey(const Key('tx_edit')));
        expectPicked('tx_edit_currency', 'INR');
        await tap(j, find.byKey(const Key('tx_edit_currency_AED')));
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('tx_edit_amount')))
              .controller!
              .text,
          (3500 / aedToInr).toStringAsFixed(2),
        );
        await tap(j, find.byKey(const Key('tx_edit_save')));
        expect(await ledger(j), ['INR 350000 Example Diner']);

        // Back to AED with the same number typed: "it was AED 3,500". (The
        // payment's page is still open: nothing changed.)
        await tap(j, find.byKey(const Key('tx_edit')));
        await tap(j, find.byKey(const Key('tx_edit_currency_AED')));
        await tester.enterText(find.byKey(const Key('tx_edit_amount')), '3500');
        await j.settle(2);
        await tap(j, find.byKey(const Key('tx_edit_save')));
        expect(await ledger(j), ['AED 350000 Example Diner']);
        expect((await overview(j)).spent, closeTo(3500 * aedToInr, 0.01));
        expect(j.app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    }, timeout: const Timeout(Duration(minutes: 3)));

    testWidgets('AED home: a ₹ payment on an AED card keeps the rupees, shows '
        'the AED charge and counts in AED ($x)', (tester) async {
      final j = await open(tester, HomeCurrency.aed, scale: scale);
      await qaGuard(j.app, () async {
        final repo = j.app.container.read(repositoryProvider);
        final card = await j.app.real(
          () => repo.addCard(catalogId: 'adcb-365-cashback', last4: '4321'),
        );
        invalidateLedgerIn(j.app.container);
        j.app.container.invalidate(myCardsProvider);
        await j.settle(4);
        final b = await book(j);
        final inrToAed = b.fxTo('INR', 'AED')!;
        final aed = 500 * inrToAed;

        await openAdd(j, 'Example Chai', '500');
        expectPicked('manual_currency', 'AED');
        await tap(j, find.byKey(const Key('manual_currency_INR')));
        expectPicked('manual_currency', 'INR');
        // The card it goes on (picked for them) bills in AED.
        expect(
          find.byKey(const Key('manual_fx_line')),
          findsOneWidget,
          reason: j.app.visibleText.join(' | '),
        );
        expect(
          find.text(
            'About ${Money.fmt(aed, 'AED')} in your totals at today\'s rate. '
            'Your card is charged about ${Money.fmt(aed, 'AED')} until the '
            'bank\'s figure arrives.',
          ),
          findsOneWidget,
          reason: j.app.visibleText.join(' | '),
        );
        await saveAdd(j);

        // Stored as what was paid, on the card.
        final r = (await rows(j)).single;
        expect('${r.currency} ${r.amountMinor}', 'INR 50000');
        expect(r.accountId, card.id);
        // The card engines read the AED estimate, the rupees ride along.
        final t = (await txs(j)).single;
        expect(t.currency, 'AED');
        expect(t.amount, closeTo(aed, 0.01));
        expect(t.foreign?.currency, 'INR');
        expect(t.foreign?.amount, 500);
        expect(t.foreign?.approximate, isTrue);
        expect((await overview(j)).spent, closeTo(aed, 0.01));
        await expectBudgetHero(j, 'AED');

        // The row: the AED figure, and what was paid beside it.
        await j.app.go('/activity');
        expect(
          find.textContaining(Money.fmt(aed, 'AED')),
          findsWidgets,
          reason: j.app.visibleText.join(' | '),
        );
        expect(find.textContaining('Paid ₹500.00'), findsOneWidget);
        await tap(j, find.text('Example Chai'));
        expect(
          find.text('Paid ₹500.00 · at today\'s rate'),
          findsOneWidget,
          reason: j.app.visibleText.join(' | '),
        );

        // Edit starts in the home currency, as the row shows it, and says
        // what was paid.
        String field() => tester
            .widget<TextField>(find.byKey(const Key('tx_edit_amount')))
            .controller!
            .text;
        await tap(j, find.byKey(const Key('tx_edit')));
        expectPicked('tx_edit_currency', 'AED');
        expect(field(), aed.toStringAsFixed(2));
        expect(
          find.text('Charged as ₹500.00. A new amount here is in AED.'),
          findsOneWidget,
        );
        // One tap to ₹ shows what was paid, never AED's number as rupees.
        await tap(j, find.byKey(const Key('tx_edit_currency_INR')));
        expectPicked('tx_edit_currency', 'INR');
        expect(field(), '500');
        expect(find.byKey(const Key('tx_edit_fx_note')), findsNothing);
        expect(find.byKey(const Key('tx_edit_fx_line')), findsOneWidget);
        // Nothing changed: saving changes nothing.
        await tap(j, find.byKey(const Key('tx_edit_save')));
        expect((await rows(j)).single.amountMinor, 50000);
        expect((await rows(j)).single.currency, 'INR');
        expect((await txs(j)).single.edited, isFalse);
        // A new rupee amount: kept in rupees, the AED figure follows. (The
        // payment's page is still open: nothing changed.)
        await tap(j, find.byKey(const Key('tx_edit')));
        await tap(j, find.byKey(const Key('tx_edit_currency_INR')));
        await tester.enterText(find.byKey(const Key('tx_edit_amount')), '650');
        await j.settle(2);
        await tap(j, find.byKey(const Key('tx_edit_save')));
        final r2 = (await rows(j)).single;
        expect('${r2.currency} ${r2.amountMinor}', 'INR 65000');
        expect(r2.accountId, card.id);
        expect((await overview(j)).spent, closeTo(650 * inrToAed, 0.01));
        await j.app.go('/activity');
        expect(find.textContaining('Paid ₹650.00'), findsOneWidget);
        expect(j.app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    }, timeout: const Timeout(Duration(minutes: 3)));

    testWidgets('AED home: saying "spent 500 rupees at Example Chai" keeps '
        'the rupees, no form ($x)', (tester) async {
      final mic = FakeVoiceRecognizer();
      final j = await open(tester, HomeCurrency.aed, scale: scale, mic: mic);
      await qaGuard(j.app, () async {
        await j.app.go('/budget');
        await tapQuickAction(tester, 'quick_voice');
        await j.settle(6);
        expect(find.byKey(const Key('voice_listening')), findsOneWidget);
        mic.say('spent 500 rupees at example chai');
        await j.settle(8);
        expect(find.byKey(const Key('voice_check')), findsNothing);
        expect(find.byKey(const Key('voice_recorded')), findsOneWidget);
        expect(
          find.textContaining('₹500.00'),
          findsWidgets,
          reason: j.app.visibleText.join(' | '),
        );
        final r = (await rows(j)).single;
        expect('${r.currency} ${r.amountMinor}', 'INR 50000');
        final b = await book(j);
        expect(
          (await overview(j)).spent,
          closeTo(500 * b.fxTo('INR', 'AED')!, 0.01),
        );
        expect(j.app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    }, timeout: const Timeout(Duration(minutes: 3)));

    testWidgets('INR home: a split said in dirhams gets a look, typed in ₹ '
        'with the dirhams in the note ($x)', (tester) async {
      final mic = FakeVoiceRecognizer();
      final j = await open(tester, HomeCurrency.inr, scale: scale, mic: mic);
      await qaGuard(j.app, () async {
        await j.app.go('/budget');
        await tapQuickAction(tester, 'quick_voice');
        await j.settle(6);
        mic.say('100 dirhams at example mart split with sam');
        await j.settle(8);
        // Splits are kept in the home currency: nothing saved, a look first.
        expect(
          find.byKey(const Key('voice_check')),
          findsOneWidget,
          reason: j.app.visibleText.join(' | '),
        );
        expect(find.text('Check the INR amount'), findsOneWidget);
        expect(await rows(j), isEmpty);
        await tap(j, find.text('Type it'));
        expect(find.text('Add a payment'), findsOneWidget);
        // In rupees, the amount left to type, the dirhams kept in the note,
        // and the split offered.
        expectPicked('manual_currency', 'INR');
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('manual_amount')))
              .controller!
              .text,
          isEmpty,
        );
        expect(find.textContaining('AED 100.00'), findsWidgets);
        expect(find.byKey(const Key('manual_split')), findsOneWidget);
        expect(await rows(j), isEmpty);
        expect(j.app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    }, timeout: const Timeout(Duration(minutes: 3)));

    testWidgets('INR home: saying "AED 40 at Example Diner" keeps the '
        'dirhams and counts in ₹ ($x)', (tester) async {
      final mic = FakeVoiceRecognizer();
      final j = await open(tester, HomeCurrency.inr, scale: scale, mic: mic);
      await qaGuard(j.app, () async {
        await j.app.go('/budget');
        await tapQuickAction(tester, 'quick_voice');
        await j.settle(6);
        mic.say('aed 40 at example diner');
        await j.settle(8);
        expect(find.byKey(const Key('voice_check')), findsNothing);
        expect(
          find.byKey(const Key('voice_recorded')),
          findsOneWidget,
          reason: j.app.visibleText.join(' | '),
        );
        expect(find.textContaining('AED 40.00'), findsWidgets);
        final r = (await rows(j)).single;
        expect('${r.currency} ${r.amountMinor}', 'AED 4000');
        final b = await book(j);
        expect(
          (await overview(j)).spent,
          closeTo(40 * b.fxTo('AED', 'INR')!, 0.01),
        );
        await expectBudgetHero(j, 'INR');
        expect(j.app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    }, timeout: const Timeout(Duration(minutes: 3)));

    testWidgets('Ask Pulse: "spent 500 rupees at Example Chai" with AED home '
        'is added as ₹500 after a look at both figures ($x)', (tester) async {
      final j = await open(tester, HomeCurrency.aed, scale: scale, ask: true);
      await qaGuard(j.app, () async {
        final b = await book(j);
        final aed = 500 * b.fxTo('INR', 'AED')!;
        await j.app.go('/budget');
        await tapQuickAction(tester, 'assistant_button');
        await j.settle(4);
        await tester.enterText(
          find.byKey(const Key('assistant_input')),
          'spent 500 rupees at Example Chai',
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('assistant_send')));
        await j.settle(16);
        final text = [
          for (final e in find.byType(RichText).evaluate())
            (e.widget as RichText).text.toPlainText(),
        ].join('\n');
        expect(text, contains('Add ₹500.00 at "Example Chai"'), reason: text);
        expect(
          text,
          contains('about ${aed.toStringAsFixed(2)} AED at today\'s rate'),
          reason: text,
        );
        // Nothing is added before the confirm.
        expect(await rows(j), isEmpty);
        await tap(j, find.byKey(const Key('assistant_confirm')));
        await j.settle(6);
        final r = (await rows(j)).single;
        expect('${r.currency} ${r.amountMinor}', 'INR 50000');
        expect((await overview(j)).spent, closeTo(aed, 0.01));
        expect(j.app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}

/// True when the segment `${prefix}_$code` is marked selected for screen
/// readers (the currency switch marks the picked one).
bool isPicked(String prefix, String code) {
  final seg = find.byKey(Key('${prefix}_$code'));
  if (seg.evaluate().isEmpty) return false;
  final s = find.ancestor(of: seg, matching: find.byType(Semantics)).first;
  return (s.evaluate().first.widget as Semantics).properties.selected == true;
}
