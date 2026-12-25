import 'insights.dart' show SafeToSpend;

/// Why there is nothing free to spend, in one sentence; null when there is
/// something, or when Pulse cannot know ([SafeToSpend.known]). Names only
/// what is really there, and holds no amount: the figures sit next to it.
String? safeUsedUpLine(SafeToSpend v) {
  if (!v.known || v.available > 0) return null;
  // The lower of the two limits is the one that ran out.
  final byCash = v.cash - v.bills - v.cardDues - v.goals;
  final byBudget = v.budgetLeft - v.bills - v.goals;
  final cash = byCash <= byBudget;
  if (cash ? v.cash <= 0 : v.budgetLeft <= 0) {
    return cash
        ? 'Your account balance is used up.'
        : 'This month\'s budget is used up.';
  }
  final what = [
    if (v.bills > 0) 'bills still to come',
    // Card bills come out of cash, not the budget.
    if (cash && v.cardDues > 0) 'card dues',
    if (v.goals > 0) 'goals',
  ];
  final list = what.length < 2
      ? what.join()
      : '${what.sublist(0, what.length - 1).join(', ')} and ${what.last}';
  final need =
      '${list[0].toUpperCase()}${list.substring(1)} need everything '
      '${cash ? 'in your account' : 'left in your budget'}.';
  return need;
}
