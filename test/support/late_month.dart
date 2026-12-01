/// The 28th of the current month at noon.
///
/// The mock ledger is built relative to "now". Run on the 1st of a month the
/// current month is empty and amounts, charts and suggestions differ from
/// every other day, so tests that assert exact figures pin the mock to a
/// late-month day instead of depending on the date they happen to run.
DateTime lateMonthNow() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, 28, 12);
}
