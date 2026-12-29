import 'dart:typed_data';

import '../core/engine/sheet_export.dart';
import '../core/source/payment_source.dart' show SourceBook;
import 'budget_plan_service.dart';
import 'models.dart';

String _day(DateTime d) {
  final l = d.toLocal();
  return '${l.year.toString().padLeft(4, '0')}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
}

double _aed(int minor) => minor / 100;

/// The month's budget, every column the Budget screen shows, one row per
/// category. Amounts are numbers in the home [currency] (#579), named in
/// each heading, so a sheet can total them.
SheetTable budgetTable(
  BudgetPlanView plan,
  List<SpendCategory> cats, {
  String currency = 'AED',
}) {
  String name(String id) => cats
      .firstWhere((c) => c.id == id, orElse: () => SpendCategory(id, id))
      .label;
  final c = currency;
  final rows = <List<Cell>>[
    [
      'Category',
      'Monthly budget ($c)',
      'Spent this month ($c)',
      'Remaining ($c)',
      'Group',
      'Carried in ($c)',
      'Rolls over',
      'Moved in/out ($c)',
      'Yearly or cycle cost ($c)',
      'Cycle (months)',
      'Month',
    ],
    for (final r in plan.rows)
      [
        name(r.id),
        _aed(r.plannedMinor),
        _aed(r.spentMinor),
        _aed(r.remainingMinor),
        r.group.label,
        _aed(r.carryMinor ?? 0),
        r.config.rollover ? 'Yes' : 'No',
        _aed(r.movedMinor),
        r.config.cycleCostMinor > 0 ? _aed(r.config.cycleCostMinor) : null,
        r.config.cycleCostMinor > 0 ? r.config.cycleMonths : null,
        plan.month,
      ],
  ];
  return SheetTable('Budget', rows);
}

/// Every payment, newest first, with every field the app keeps. Amount is
/// always positive; Type says Expense or Income, as an imported ledger expects.
/// Amounts are in the home [currency] (#579) where a rate exists.
///
/// Account is named by [sources], the one resolver the screens use (#512);
/// without it, the label captured with each payment.
SheetTable transactionsTable(
  List<Transaction> txs, {
  SourceBook? sources,
  String currency = 'AED',
}) {
  final book = sources ?? SourceBook();
  final sorted = [...txs]..sort((a, b) => b.date.compareTo(a.date));
  final inAed = currency == 'AED';
  return SheetTable('Transactions', [
    [
      'Date',
      'Description',
      'Category',
      'Amount ($currency)',
      'Type',
      'Account',
      'Source',
      'Reviewed',
      'Excluded from budget',
      'Pending hold',
      'Notes',
    ],
    for (final t in sorted)
      [
        _day(t.date),
        t.merchant,
        t.category.label,
        inAed ? t.amount : (t.homeAmount ?? t.amount),
        t.isIncome ? 'Income' : 'Expense',
        book.ofTx(t).label,
        t.source.label,
        t.reviewed ? 'Yes' : 'No',
        t.excluded ? 'Yes' : 'No',
        t.pendingHold ? 'Yes' : 'No',
        t.receiptNotes ?? '',
      ],
  ]);
}

class SpreadsheetExport {
  const SpreadsheetExport._();

  /// One workbook: Budget and Transactions sheets.
  static Uint8List xlsx(
    BudgetPlanView? plan,
    List<SpendCategory> cats,
    List<Transaction> txs, {
    SourceBook? sources,
    String currency = 'AED',
  }) => buildXlsx([
    if (plan != null) budgetTable(plan, cats, currency: currency),
    transactionsTable(txs, sources: sources, currency: currency),
  ]);

  static String budgetCsv(
    BudgetPlanView plan,
    List<SpendCategory> cats, {
    String currency = 'AED',
  }) => buildCsv(budgetTable(plan, cats, currency: currency).rows);
  static String transactionsCsv(
    List<Transaction> txs, {
    SourceBook? sources,
    String currency = 'AED',
  }) => buildCsv(
    transactionsTable(txs, sources: sources, currency: currency).rows,
  );
}
