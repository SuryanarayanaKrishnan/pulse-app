/// The four kinds of money movement Activity can filter by (#339).
///
/// Every payment is exactly one kind, so the four filters split the list with
/// nothing counted twice and nothing left out:
///
/// - **Money in**: salary, refunds and anything else that arrived from
///   outside.
/// - **Moved**: money that is still the person's own: transfers between their
///   accounts, card bill payments and savings or investments.
/// - **Bills**: the fixed monthly costs: rent, loans, utilities, telecom,
///   school fees and other fixed expenses.
/// - **Spent**: everything else that went out.
///
/// Pure and on-device; the category and the transfer mark decide it.
library;

import '../../data/models.dart';

enum ActivityKind {
  spent('Spent'),
  bills('Bills'),
  moved('Moved'),
  moneyIn('Money in');

  const ActivityKind(this.label);
  final String label;

  static ActivityKind? byName(String? name) {
    for (final k in values) {
      if (k.name == name) return k;
    }
    return null;
  }
}

/// Category ids that are bills: fixed costs that come back every month.
const billCategoryIds = {
  'rent',
  'car_loan',
  'home_loan',
  'utilities',
  'telecom',
  'fixed_expenses',
  'education',
};

/// Category ids whose money stays the person's own.
const movedCategoryIds = {'savings'};

ActivityKind activityKindOf(Transaction tx) {
  if (tx.isOwnTransfer ||
      tx.category.isTransfer ||
      movedCategoryIds.contains(tx.category.id)) {
    return ActivityKind.moved;
  }
  if (tx.isIncome) return ActivityKind.moneyIn;
  if (billCategoryIds.contains(tx.category.id)) return ActivityKind.bills;
  return ActivityKind.spent;
}

/// Net money for one Activity day header, in the home currency: money in
/// minus money out, so a normal spending day is negative and payday is
/// positive.
///
/// Honest-total rules, matching the rest of the app: excluded lines,
/// moves between your own accounts, pending holds and lines with no rate to
/// the home currency do not count; a split counts only your share; a refund nets back
/// against spending. Pure and on-device.
double activityNet(Iterable<Transaction> txs) {
  var net = 0.0;
  for (final t in txs) {
    if (t.excluded || t.isOwnTransfer || t.pendingHold) continue;
    // In the home currency (#583), money in and money out alike; a payment
    // with no rate is left out. For AED: AED payments only, as before.
    final home = t.homeAmount;
    if (home == null) continue;
    // spendAmount already nets refunds and split shares for money out.
    net += t.isIncome ? home : -t.spendAmount;
  }
  return net;
}
