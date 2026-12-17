import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/ai/answer_card.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/ai/assistant_quick.dart';
import 'package:pulse/core/ai/assistant_services.dart' show SubLine;
import 'package:pulse/data/insights.dart' show SafeToSpend;
import 'package:pulse/data/models.dart';

import '../../qa/harness.dart';
import '../../support/quick_actions.dart';

/// Goldens for the structured Ask Pulse answers (#501, #503), light and
/// dark, in the Ask sheet on an iPhone 15 Pro (393 pt wide). Fixed dates,
/// synthetic data only.
class _Preset extends AssistantChatController {
  _Preset(this.preset);
  final AssistantChat preset;
  @override
  AssistantChat build() => preset;
}

final _now = DateTime(2026, 12, 16, 10);

Transaction _tx(String m, double a, DateTime d, SpendCategory c) => Transaction(
  id: '$m$d',
  merchant: m,
  amount: a,
  category: c,
  date: d,
  source: TxSource.sms,
  cardId: 'c1',
  accountLabel: 'Example Bank Card',
);

/// Question, plain fallback and card for each kind of answer.
Map<String, (String, AnswerCard)> scenarios() => {
  'due': (
    "What's due in the next 14 days?",
    dueSoonCard(
      [
        (what: 'Streamly', amount: 74, on: DateTime(2026, 12, 17)),
        (what: 'Example Card ••1234', amount: 59, on: DateTime(2026, 12, 17)),
      ],
      _now,
      days: 14,
      payday: DateTime(2026, 12, 25),
      reservedMinor: 50000,
      reservedUntil: DateTime(2026, 12, 25),
      cardsRead: 1,
      subsRead: 3,
    )!,
  ),
  'afford': (
    'Can I afford 800 at Example Home?',
    affordCard(
      amount: 800,
      s: const SafeToSpend(
        today: 120,
        available: 1240,
        bills: 300,
        cardDues: 450,
        goals: 200,
        daysLeft: 9,
        nextPayday: null,
      ),
      now: _now,
      where: 'Example Home',
      card: const BestCardPick(name: 'Example Cashback', ratePct: 5),
      cardBack: 40,
    ),
  ),
  'compare': (
    'Compare this month to last month',
    monthCompareCard(
      thisMonth: 2140.5,
      lastToSameDay: 1890,
      lastWhole: 4320,
      start: DateTime(2026, 12, 1),
      today: DateTime(2026, 12, 16),
      lastStart: DateTime(2026, 11, 1),
      lastSameDay: DateTime(2026, 11, 16),
      lastEnd: DateTime(2026, 11, 30),
      now: _now,
    ),
  ),
  'spend': (
    'Where is my money going?',
    spendByCategoryCard(
      const [
        BudgetLine(
          category: SpendCategory.groceries,
          planned: 1500,
          spent: 920,
        ),
        BudgetLine(category: SpendCategory.dining, planned: 600, spent: 710),
        BudgetLine(category: SpendCategory.transport, planned: 400, spent: 260),
        BudgetLine(category: SpendCategory.shopping, planned: 0, spent: 180),
      ],
      _now,
      from: DateTime(2026, 12, 1),
      planned: 3000,
      daysLeft: 16,
    )!,
  ),
  'shop': (
    'How much did I spend at Example Market this month?',
    paymentsCard(
      [
        _tx(
          'Example Market',
          230.5,
          DateTime(2026, 12, 14),
          SpendCategory.groceries,
        ),
        _tx(
          'Example Market',
          96,
          DateTime(2026, 12, 9),
          SpendCategory.groceries,
        ),
        _tx(
          'Example Market',
          141.25,
          DateTime(2026, 12, 2),
          SpendCategory.groceries,
        ),
      ],
      _now,
      from: DateTime(2026, 12, 1),
      periodLabel: 'this month',
      what: 'at **Example Market**',
    )!,
  ),
  'subs': (
    'Which subscriptions should I look at?',
    subscriptionsCard(const [
      SubLine(
        key: 'a',
        merchant: 'Streamly',
        cadence: 'monthly',
        amountMinor: 5900,
        nextOn: '2026-12-17',
      ),
      SubLine(
        key: 'b',
        merchant: 'Gymly',
        cadence: 'yearly',
        amountMinor: 120000,
        nextOn: '2027-06-01',
        flags: ['priceRise'],
      ),
      SubLine(
        key: 'c',
        merchant: 'Musicly',
        cadence: 'monthly',
        amountMinor: 2500,
        nextOn: '2026-12-28',
      ),
    ], _now)!,
  ),
};

void main() {
  for (final dark in [false, true]) {
    for (final e in scenarios().entries) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('answer golden ${e.key} $mode', (tester) async {
        final (q, card) = e.value;
        final app = await launchApp(
          tester,
          data: QaData.empty,
          location: '/home',
          dark: dark,
          size: const Size(393, 852),
          dpr: 1,
          overrides: [
            assistantAccessProvider.overrideWithValue(AssistantAccess.ready),
            assistantChatProvider.overrideWith(
              () => _Preset(
                AssistantChat(
                  lines: [
                    ChatLine.me(q),
                    ChatLine.bot(
                      leadText(card.leadParts),
                      const [],
                      card,
                      const ['Checking'],
                      const Duration(milliseconds: 900),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
        try {
          await tapQuickAction(tester, 'assistant_button');
          await app.settle(6);
          final errors = app.errors.drain();
          app.errors.uninstall();
          expect(errors, isEmpty, reason: 'framework errors in ${e.key}');
          expect(
            find.byKey(const Key('assistant_answer_card')),
            findsOneWidget,
          );
          // The answer alone (its list item has its own repaint
          // boundary): the Home behind the sheet shows today's date, which
          // would change the picture every day.
          await expectLater(
            find.byKey(const Key('assistant_answer_card')),
            matchesGoldenFile('goldens/answer_${e.key}_$mode.png'),
          );
        } finally {
          await shutDown(tester);
        }
      });
    }
  }
}
