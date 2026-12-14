import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/transactions/tx_detail_sheet.dart';
import 'package:pulse/features/transactions/tx_impact.dart';

import '../household/household_widget_test.dart' show Rig;

/// "What this changed" (prototype): consequence lines only from data that
/// exists. Synthetic payments only.
final _now = DateTime(2026, 12, 14, 11);

Transaction _tx({
  double amount = 120,
  SpendCategory category = SpendCategory.groceries,
  DateTime? date,
  bool isIncome = false,
  bool excluded = false,
  bool refund = false,
  String currency = 'AED',
  String? transferKind,
  double othersShare = 0,
  List<String> sources = const [],
}) => Transaction(
  id: 'i1',
  merchant: 'Example Grocer',
  amount: amount,
  category: category,
  date: date ?? DateTime(2026, 12, 13, 18),
  source: TxSource.sms,
  sources: sources,
  cardId: 'card1',
  accountLabel: 'Example Bank Cashback ••1234',
  isIncome: isIncome,
  excluded: excluded,
  refund: refund,
  currency: currency,
  transferKind: transferKind,
  othersShare: othersShare,
);

BudgetOverview _budget({double planned = 1000, double spent = 640}) =>
    BudgetOverview(
      planned: planned,
      spent: spent,
      daysLeft: 17,
      daysInMonth: 31,
      lines: [
        BudgetLine(
          category: SpendCategory.groceries,
          planned: planned,
          spent: spent,
        ),
      ],
      trend: const [],
      topMerchants: const [],
      byCard: const {},
      byAccount: const {},
      autoCaptured: 0,
      manual: 0,
    );

CreditCard _card({double rate = 5, RewardCap? cap}) => CreditCard(
  id: 'card1',
  issuer: 'Example Bank',
  name: 'Cashback',
  last4: '1234',
  network: CardNetwork.visa,
  gradient: const [Colors.teal, Colors.blue],
  limit: 20000,
  balance: 1200,
  dueDate: DateTime(2027, 1, 5),
  minDue: 100,
  rewardsLabel: '5% groceries',
  rewardPoints: 0,
  rewardValueAed: 0,
  categoryRates: {SpendCategory.groceries: rate},
  caps: cap == null ? const {} : {SpendCategory.groceries: cap},
);

List<String> _texts(List<TxImpactLine> lines) => [
  for (final l in lines) l.text,
];

void main() {
  group('txImpactLines', () {
    test('budget + card + merged provenance, all from real data', () {
      final lines = txImpactLines(
        _tx(sources: ['sms', 'email']),
        category: SpendCategory.groceries,
        budget: _budget(),
        card: _card(cap: const RewardCap(limit: 150, used: 61)),
        now: _now,
      );
      expect(_texts(lines), [
        'Groceries this month: AED 640 of AED 1,000 planned · AED 360 left',
        'Earns about AED 6 back on Example Bank Cashback · '
            'AED 89 of Groceries cap left',
        'Seen 2 ways (sms + email) — counted once',
      ]);
    });

    test('over plan says so; no plan invents no number', () {
      expect(
        _texts(
          txImpactLines(
            _tx(),
            category: SpendCategory.groceries,
            budget: _budget(spent: 1120),
            now: _now,
          ),
        ),
        [
          'Groceries this month: AED 1,120 of AED 1,000 planned · AED 120 over plan',
        ],
      );
      expect(
        _texts(
          txImpactLines(_tx(), category: SpendCategory.groceries, now: _now),
        ),
        ['Counts toward Groceries this month'],
      );
    });

    test('last month never borrows this month budget figures', () {
      expect(
        _texts(
          txImpactLines(
            _tx(date: DateTime(2026, 11, 20)),
            category: SpendCategory.groceries,
            budget: _budget(),
            now: _now,
          ),
        ),
        ['Counted in November Groceries'],
      );
    });

    test('excluded, transfer, foreign, income and refund are honest', () {
      String only(Transaction tx) => _texts(
        txImpactLines(
          tx,
          category: tx.category,
          budget: _budget(),
          card: _card(),
          now: _now,
        ),
      ).join('|');
      expect(only(_tx(excluded: true)), 'Not counted in budgets or totals');
      expect(only(_tx(transferKind: 'card_bill')), contains('not spending'));
      expect(only(_tx(currency: 'USD')), contains('not added into AED totals'));
      expect(
        only(_tx(isIncome: true, category: SpendCategory.salary)),
        'Counts as Salary income, not spending',
      );
      expect(
        only(_tx(refund: true, isIncome: true)),
        contains('Refund lowers Groceries'),
      );
    });

    test('split: only your share counts', () {
      expect(
        _texts(
          txImpactLines(
            _tx(othersShare: 60),
            category: SpendCategory.groceries,
            now: _now,
          ),
        ).single,
        contains('Your share AED 60 counts; AED 60 is owed back'),
      );
    });

    test('unknown card claims no cashback; known zero-rate says none', () {
      expect(
        _texts(
          txImpactLines(_tx(), category: SpendCategory.groceries, now: _now),
        ).length,
        1,
      );
      expect(
        _texts(
          txImpactLines(
            _tx(),
            category: SpendCategory.groceries,
            card: _card(rate: 0),
            now: _now,
          ),
        ).last,
        contains('No cashback'),
      );
    });
  });

  group('addImpactLine', () {
    test('preview before save; null without an amount', () {
      expect(
        addImpactLine(
          amount: 120,
          category: SpendCategory.groceries,
          income: false,
          date: _now,
          budget: _budget(),
          card: _card(),
          now: _now,
        ),
        'Groceries: AED 240 left this month after this · about AED 6 back',
      );
      expect(
        addImpactLine(
          amount: null,
          category: SpendCategory.groceries,
          income: false,
          date: _now,
          now: _now,
        ),
        isNull,
      );
    });
  });

  testWidgets('detail shows What this changed under the amount', (
    tester,
  ) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tx = _tx(date: DateTime.now(), sources: ['sms', 'email']);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await Rig().overrides(),
          budgetProvider.overrideWith((ref) async => _budget()),
          myCardsProvider.overrideWith(
            (ref) async => [_card(cap: const RewardCap(limit: 150, used: 61))],
          ),
        ],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(child: TxDetailSheet(tx: tx)),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tx_impact_card')), findsOneWidget);
    expect(find.text('What this changed'), findsOneWidget);
    expect(find.textContaining('AED 360 left'), findsOneWidget);
    expect(find.textContaining('counted once'), findsOneWidget);
    // Edit affordances survive the new hierarchy.
    expect(find.byKey(const Key('tx_edit')), findsOneWidget);
    expect(find.byKey(const Key('tx_category')), findsOneWidget);
    expect(find.byKey(const Key('tx_paid_with')), findsOneWidget);
  });
}
