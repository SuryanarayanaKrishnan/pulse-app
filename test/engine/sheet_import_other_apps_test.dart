import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/recurring.dart' as recurring;
import 'package:pulse/core/engine/sheet_import.dart';

/// Switching wedge (#340): exports from other budget apps, synthetic only.
/// Before this, a YNAB export imported nothing and a signed export
/// (Monarch/Goodbudget shape) booked salary as a spend.
void main() {
  group('other-app exports', () {
    test('YNAB: Outflow/Inflow columns, payee and category kept', () {
      final a = analyzeCsv('''
"Account","Flag","Date","Payee","Category Group/Category","Category Group","Category","Memo","Outflow","Inflow","Cleared"
"Everyday Card","","12/01/2026","Synthetic Grocer","Food: Groceries","Food","Groceries","weekly","AED210.50","","Cleared"
"Everyday Card","","12/05/2026","Synthetic Employer","Inflow: Ready to Assign","Inflow","Ready to Assign","","","AED15,000.00","Cleared"
''');
      expect(a.transactions, hasLength(2));
      final spend = a.transactions.first;
      expect(spend.label, 'Synthetic Grocer');
      expect(spend.minor, 21050);
      expect(spend.isIncome, isFalse);
      expect(spend.categoryLabel, 'Groceries');
      expect(spend.note, 'weekly');
      final pay = a.transactions.last;
      expect(pay.minor, 1500000);
      expect(pay.isIncome, isTrue);
      expect(a.labels['synthetic grocer']!.categoryLabel, 'Groceries');
    });

    test('Monarch shape: signed amount, salary is income not a spend', () {
      final a = analyzeCsv('''
Date,Merchant,Category,Account,Original Statement,Notes,Amount,Tags
2026-12-01,Synthetic Grocer,Groceries,Card,SYNTHETIC GROCER,,-210.50,
2026-12-05,Synthetic Employer,Paychecks,Bank,SALARY,,15000.00,
2026-12-06,Synthetic Cafe,Dining,Card,CAFE,,-32.00,
''');
      expect(a.transactions, hasLength(3));
      expect(a.transactions.map((t) => t.isIncome).toList(), [
        false,
        true,
        false,
      ]);
      expect(a.transactions[1].categoryLabel, 'Paychecks');
    });

    test('signed tie: one spend, one salary still reads signed', () {
      final a = analyzeCsv('''
Date,Merchant,Category,Amount
2026-12-01,Synthetic Grocer,Groceries,-210.50
2026-12-05,Synthetic Employer,Salary,15000.00
''');
      expect(a.transactions.map((t) => t.isIncome).toList(), [false, true]);
    });

    test('Mint shape: positive amount with Transaction Type', () {
      final a = analyzeCsv('''
"Date","Description","Original Description","Amount","Transaction Type","Category","Account Name","Labels","Notes"
"12/01/2026","Synthetic Grocer","SYNTHETIC GROCER","210.50","debit","Groceries","Card","",""
"12/05/2026","Synthetic Employer","SALARY","15000.00","credit","Paycheck","Bank","",""
''');
      expect(a.transactions, hasLength(2));
      expect(a.transactions.map((t) => t.isIncome).toList(), [false, true]);
      expect(a.transactions.first.label, 'Synthetic Grocer');
      expect(a.transactions.first.categoryLabel, 'Groceries');
    });

    test('Money Manager shape: currency-code column, Income/Expense', () {
      final a = analyzeCsv('''
Date,Account,Category,Subcategory,Note,AED,Income/Expense,Description
01/12/2026,Card,Food,Groceries,,210.50,Expense,Synthetic Grocer
05/12/2026,Bank,Salary,,,15000,Income,Synthetic Employer
''');
      expect(a.transactions, hasLength(2));
      expect(a.transactions.map((t) => t.isIncome).toList(), [false, true]);
      // Description is the merchant; Category is kept beside it.
      expect(a.transactions.first.label, 'Synthetic Grocer');
      expect(a.transactions.first.categoryLabel, 'Food');
    });

    test('Goodbudget shape: Envelope is category, Name is merchant', () {
      final a = analyzeCsv('''
Date,Envelope,Account,Name,Notes,Amount,Status,Details
12/01/2026,Groceries,Card,Synthetic Grocer,,-210.50,,
12/05/2026,Income,Bank,Synthetic Employer,,15000.00,,
12/06/2026,Dining,Card,Synthetic Cafe,,-32.00,,
''');
      expect(a.transactions, hasLength(3));
      expect(a.transactions.map((t) => t.isIncome).toList(), [
        false,
        true,
        false,
      ]);
      expect(a.transactions.first.label, 'Synthetic Grocer');
      expect(a.transactions.first.categoryLabel, 'Groceries');
    });

    test('personal sheet unchanged: positive spends, INCOME group, '
        'negative row is a refund back', () {
      final a = analyzeCsv('''
Date,Group,Item,Amount,Comment
01/12/2026,FIXED,Rent,"3,500.00",
02/12/2026,PERSONAL,Groceries,210.50,
03/12/2026,PERSONAL,Groceries refund,-50.00,
05/12/2026,INCOME,Salary,"15,000.00",
''');
      expect(a.transactions, hasLength(4));
      expect(a.transactions.map((t) => t.isIncome).toList(), [
        false,
        false,
        true,
        true,
      ]);
    });

    test('an offer row in a ledger never books, and says so', () {
      final a = analyzeCsv('''
Date,Merchant,Category,Amount
2026-12-01,Synthetic Grocer,Groceries,-210.50
2026-12-02,Get AED 500 cashback offer,Promo,500.00
2026-12-03,Synthetic Cafe,Dining,-32.00
''');
      expect(a.transactions, hasLength(2));
      expect(a.transactions.every((t) => !t.isIncome), isTrue);
      expect(a.warnings.join(' '), contains('offer row'));
    });

    test('foreign currency symbols in amount cells still read', () {
      expect(parseAmountMinor(r'$210.50'), 21050);
      expect(parseAmountMinor('€32.00'), 3200);
      expect(parseAmountMinor('USD 1,200'), 120000);
    });

    test('quarterly subscription imported from another app is detected '
        'as quarterly', () {
      final a = analyzeCsv('''
Date,Merchant,Category,Amount
2026-01-15,Synthetic Quarterly Box,Subscriptions,-90.00
2026-04-15,Synthetic Quarterly Box,Subscriptions,-90.00
2026-07-15,Synthetic Quarterly Box,Subscriptions,-90.00
2026-10-15,Synthetic Quarterly Box,Subscriptions,-90.00
''');
      expect(a.transactions, hasLength(4));
      final charges = [
        for (final t in a.transactions)
          recurring.Charge(
            CalDate(t.date.year, t.date.month, t.date.day),
            t.minor,
            t.label,
            t.label.toLowerCase(),
            'fixed_expenses',
          ),
      ];
      final series = recurring.detect(charges, const CalDate(2026, 12, 12));
      expect(series, hasLength(1));
      expect(series.single.cadence, 'quarterly');
      expect(recurring.monthlyCostMinor(series.single), 3000);
    });
  });

  // A personal budget sheet kept in Drive/Sheets, mirrored in structure
  // only: every name and amount here is invented. The criterion (#340):
  // the user's own structure and custom categories import faithfully —
  // verbatim labels and groups, Budget/Actual per month, ledger history,
  // a mapping preview that never force-merges a custom category, and a
  // re-import that adds nothing (service-level dedupe test alongside).
  group('personal sheet structure preservation (synthetic mirror)', () {
    final budgetTab = parseCsv('''
My budget,2026,,,,,,,,,,,,,,
Group,Item,Type,Jan,Feb,Mar,Apr,May,Jun,Jul,Aug,Sep,Oct,Nov,Dec,Total
INCOME,Monthly pay,Budget,"10,000","10,000","10,000","10,000","10,000","10,000","10,000","10,000","10,000","10,000","10,000","10,000","120,000"
,,Actual,0,0,0,0,0,0,0,"10,000","10,000","10,000",0,0,"30,000"
HOUSEHOLD POTS,Home base pot,Budget,"2,500","2,500","2,500","2,500","2,500","2,500","2,500","2,500","2,500","2,500","2,500","2,500","30,000"
,,Actual,0,0,0,0,0,0,0,"2,450","2,500","2,500",0,0,"7,450"
,Weekend pot,Budget,400,400,400,400,400,400,400,400,400,400,400,400,"4,800"
,,Actual,0,0,0,0,0,0,0,350,410,0,0,0,760
PERSONAL POTS,Gifts pot,Budget,200,200,200,200,200,200,200,200,200,200,200,200,"2,400"
,,Actual,0,0,0,0,0,0,0,150,0,0,0,0,150
''');
    final ledgerTab = parseCsv('''
Date,Group,Item,Amount,Comment
13/08/2026,HOUSEHOLD POTS,Home base pot,"2,450.00",synthetic rent share
14/08/2026,HOUSEHOLD POTS,Weekend pot,350.00,synthetic outing
05/09/2026,INCOME,Monthly pay,"10,000.00",
''');

    test('custom groups, labels, budget and actual survive verbatim', () {
      final a = analyzeSheets({'Budget': budgetTab, 'Ledger': ledgerTab});
      expect(a.kinds, {SheetKind.monthlyGrid, SheetKind.ledger});
      final home = a.labels['home base pot']!;
      expect(home.label, 'Home base pot');
      expect(home.group, 'HOUSEHOLD POTS');
      expect(home.budget['2026-08-01'], 250000);
      expect(home.budget['2026-12-01'], 250000);
      final weekend = a.labels['weekend pot']!;
      expect(weekend.group, 'HOUSEHOLD POTS');
      expect(weekend.budget['2026-09-01'], 40000);
      // Ledger covers Home base/Weekend, so their grid Actual is not
      // double-counted; Gifts pot exists only on the grid, so its
      // Actual months are kept as history.
      expect(home.actual, isEmpty);
      expect(a.labels['gifts pot']!.actual['2026-08-01'], 15000);
      expect(a.labels['monthly pay']!.isIncome, isTrue);
      expect(a.transactions, hasLength(3));
      expect(a.transactions.last.isIncome, isTrue);
      expect(a.historyMonths, 2);
    });

    test('mapping preview never force-merges a custom category', () {
      // A custom name is not an exact Pulse category: the preview must
      // offer it as its own category (or a clearly non-exact suggestion
      // the user confirms), never silently merge it away.
      for (final custom in ['Home base pot', 'Weekend pot', 'Gifts pot']) {
        final m = matchCategory(custom);
        expect(m?.exact ?? false, isFalse, reason: custom);
      }
      expect(matchCategory('Groceries')!.exact, isTrue);
    });

    test('12-tab shape: config taxonomy, 407-row ledger, monthly budget, '
        'splits and methods all preserved exactly', () {
      // Invented taxonomy: 6 groups, 29 items.
      const groups = {
        'INCOME': 2,
        'HOME POTS': 6,
        'FOOD POTS': 5,
        'MOVING POTS': 5,
        'FUN POTS': 6,
        'FUTURE POTS': 5,
      };
      final items = <(String, String)>[
        for (final e in groups.entries)
          for (var i = 1; i <= e.value; i++)
            (e.key, 'Synthetic ${e.key.split(' ').first.toLowerCase()} $i'),
      ];
      expect(items, hasLength(29));
      final config = <List<String>>[
        ['Group', 'Item', 'People', 'Methods'],
        for (var i = 0; i < items.length; i++)
          [
            items[i].$1,
            items[i].$2,
            i < 3 ? 'Person ${String.fromCharCode(65 + i)}' : '',
            i < 2 ? 'Method ${String.fromCharCode(65 + i)}' : '',
          ],
      ];
      var expectedTotal = 0;
      final ledger = <List<String>>[
        [
          '',
          'Date',
          'Group',
          'Item',
          'Amount',
          'Comment',
          'Method',
          'SplitID',
          'Source',
        ],
        for (var i = 0; i < 407; i++)
          () {
            final (group, item) = items[i % items.length];
            final amount = 10 + (i % 90);
            expectedTotal += amount * 100;
            return [
              '',
              '${1 + i % 12}/${1 + i % 28}/2026',
              group,
              item,
              '$amount.00',
              i % 50 == 0 ? 'synthetic note $i' : '',
              i.isEven ? 'Method A' : 'Method B',
              i % 37 == 0 ? 'SYN-$i' : '',
              i % 3 == 0 ? 'shortcut' : 'auto',
            ];
          }(),
      ];
      final a = analyzeSheets({
        'Config': config,
        'Ledger': ledger,
        'Budget': budgetTab,
        'Splits': parseCsv('''
Date,Person,Item,Amount,Settled
8/3/2026,Person A,Synthetic dinner share,120.00,No
8/9/2026,Person B,Synthetic taxi share,45.50,Yes
'''),
        for (var i = 1; i <= 8; i++)
          'Notes $i': parseCsv('Thing,Amount\nSynthetic holding $i,123\n'),
      });
      // Taxonomy exact: same groups, same items, same order.
      expect(a.taxonomy.keys.toList(), groups.keys.toList());
      expect(a.taxonomy.values.fold<int>(0, (n, l) => n + l.length), 29);
      expect(a.taxonomy['HOME POTS']!.first, 'Synthetic home 1');
      expect(a.people, ['Person A', 'Person B', 'Person C']);
      expect(a.methods, containsAll(['Method A', 'Method B']));
      // Every taxonomy item reaches the mapping preview.
      for (final (_, item) in items) {
        expect(a.labels.containsKey(item.toLowerCase()), isTrue);
      }
      // Ledger: all rows, exact total, row words preserved.
      expect(a.transactions, hasLength(407));
      expect(a.transactions.fold<int>(0, (n, t) => n + t.minor), expectedTotal);
      expect(a.transactions.first.method, 'Method A');
      expect(a.transactions.first.splitId, 'SYN-0');
      expect(a.transactions.first.source, 'shortcut');
      expect(a.transactions.first.group, 'INCOME');
      expect(a.transactions.first.isIncome, isTrue);
      // Monthly budgets preserved beside the ledger.
      expect(a.labels['home base pot']!.budget['2026-08-01'], 250000);
      // Splits preserved, not spent again.
      expect(a.splits, hasLength(2));
      expect(a.splits.first.person, 'Person A');
      expect(a.splits.first.minor, 12000);
      expect(a.splits.first.settled, isFalse);
      expect(a.splits.last.settled, isTrue);
      expect(a.warnings.join(' '), contains('Kept the "Splits" tab'));
      expect(a.warnings.join(' '), contains('"Notes 1"'));
    });

    test('a non-budget tab is left out and named, not imported', () {
      final a = analyzeSheets({
        'Budget': budgetTab,
        'Notes': parseCsv('Thing,Amount\nSynthetic holding,12345\nOther,678\n'),
      });
      expect(a.sheetsRead, ['Budget']);
      expect(a.warnings.join(' '), contains('"Notes"'));
      expect(a.labels.containsKey('synthetic holding'), isFalse);
    });
  });
}
