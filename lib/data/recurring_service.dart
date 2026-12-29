import 'package:drift/drift.dart';

import '../core/engine/dates.dart';
import '../core/engine/merchants.dart' show merchantKey;
import '../core/engine/recurring.dart' show Charge;
import '../core/engine/recurring_overrides.dart';
import '../core/engine/recurring_plan.dart';
import '../core/engine/spend_report.dart';
import 'local/database.dart';
import 'models.dart';

/// Where the user's confirm / ignore verdicts, hand-added subscriptions and
/// edits live.
abstract interface class RecurringStore {
  Future<Map<String, RecChoice>> choices();

  /// Records [choice] for [seriesKey]; null clears it.
  Future<void> setChoice(
    String seriesKey,
    RecChoice? choice, {
    String merchant = '',
  });

  /// Subscriptions added by hand and edits to detected ones.
  Future<List<RecOverride>> overrides();

  /// Saves [o] (replacing any override with its key).
  Future<void> saveOverride(RecOverride o);

  /// Removes the override for [seriesKey]: a hand-added subscription goes, an
  /// edited one is back as Pulse found it.
  Future<void> deleteOverride(String seriesKey);
}

CalDate? _day(String? iso) {
  if (iso == null || iso.isEmpty) return null;
  try {
    return CalDate.parse(iso);
  } on Object {
    return null;
  }
}

RecOverride overrideFromRow(RecurringOverrideRow r) => RecOverride(
  key: r.seriesKey,
  manual: r.manual,
  name: r.name,
  amountMinor: r.amountMinor,
  cadence: r.cadence,
  nextOn: _day(r.nextOn),
  accountId: r.accountId,
  categoryId: r.categoryId,
  stoppedOn: _day(r.stoppedOn),
  pausedUntil: _day(r.pausedUntil),
);

RecurringOverridesCompanion overrideToRow(RecOverride o) =>
    RecurringOverridesCompanion(
      seriesKey: Value(o.key),
      manual: Value(o.manual),
      name: Value(o.name),
      amountMinor: Value(o.amountMinor),
      cadence: Value(o.cadence),
      nextOn: Value(o.nextOn?.toIso()),
      accountId: Value(o.accountId),
      categoryId: Value(o.categoryId),
      stoppedOn: Value(o.stoppedOn?.toIso()),
      pausedUntil: Value(o.pausedUntil?.toIso()),
      updatedAt: Value(DateTime.now().toUtc()),
    );

class DriftRecurringStore implements RecurringStore {
  DriftRecurringStore(this.db);
  final PulseDatabase db;

  @override
  Future<Map<String, RecChoice>> choices() async => {
    for (final r in await db.select(db.recurringChoices).get())
      if (RecChoice.tryParse(r.choice) != null)
        r.seriesKey: RecChoice.tryParse(r.choice)!,
  };

  @override
  Future<void> setChoice(
    String seriesKey,
    RecChoice? choice, {
    String merchant = '',
  }) async {
    if (choice == null) {
      await (db.delete(
        db.recurringChoices,
      )..where((t) => t.seriesKey.equals(seriesKey))).go();
      return;
    }
    var name = merchant;
    if (name.isEmpty) {
      name =
          (await (db.select(
                db.recurringChoices,
              )..where((t) => t.seriesKey.equals(seriesKey))).getSingleOrNull())
              ?.merchant ??
          '';
    }
    await db
        .into(db.recurringChoices)
        .insertOnConflictUpdate(
          RecurringChoicesCompanion(
            seriesKey: Value(seriesKey),
            choice: Value(choice.name),
            merchant: Value(name),
            decidedAt: Value(DateTime.now().toUtc()),
          ),
        );
  }

  @override
  Future<List<RecOverride>> overrides() async => [
    for (final r in await db.select(db.recurringOverrides).get())
      overrideFromRow(r),
  ];

  @override
  Future<void> saveOverride(RecOverride o) =>
      db.into(db.recurringOverrides).insertOnConflictUpdate(overrideToRow(o));

  @override
  Future<void> deleteOverride(String seriesKey) => (db.delete(
    db.recurringOverrides,
  )..where((t) => t.seriesKey.equals(seriesKey))).go();
}

/// For demo data and tests: choices last until the app closes.
class MemoryRecurringStore implements RecurringStore {
  final _m = <String, RecChoice>{};

  @override
  Future<Map<String, RecChoice>> choices() async => Map.of(_m);

  @override
  Future<void> setChoice(
    String seriesKey,
    RecChoice? choice, {
    String merchant = '',
  }) async {
    if (choice == null) {
      _m.remove(seriesKey);
    } else {
      _m[seriesKey] = choice;
    }
  }

  final _o = <String, RecOverride>{};

  @override
  Future<List<RecOverride>> overrides() async => _o.values.toList();

  @override
  Future<void> saveOverride(RecOverride o) async => _o[o.key] = o;

  @override
  Future<void> deleteOverride(String seriesKey) async => _o.remove(seriesKey);
}

/// Spending as the detector sees it: debits that are not excluded, income or
/// transfers, keyed by normalised merchant.
///
/// Amounts are in the home currency (#583), like every total: a payment in
/// another currency counts at its converted figure, and one with no rate is
/// left out. For AED this is the amount as loaded.
List<Charge> chargesFrom(Iterable<Transaction> txs) => [
  for (final t in txs)
    if (!t.isIncome && !t.excluded && !t.category.isIncome)
      if (merchantKey(t.merchant) case final key?)
        if (t.homeAmount case final home?)
          Charge(
            toDubaiDate(t.date),
            (home * 100).round(),
            t.merchant,
            key,
            t.category.id,
          ),
];

/// Spend rows for the Reports page: expense-category debits that are not
/// excluded (card payments and transfers are not spend).
List<SpendRow> spendRowsFrom(Iterable<Transaction> txs) => [
  for (final t in txs)
    if (!t.isIncome &&
        !t.excluded &&
        !t.category.isIncome &&
        !t.category.isTransfer)
      SpendRow(
        date: toDubaiDate(t.date),
        // Your share only when split, as on the Budget tab, in the home
        // currency (#583); a payment with no rate is left out (0).
        amountMinor: (t.refund ? 0 : t.spendAmount * 100).round(),
        categoryId: t.category.id,
        merchant: t.merchant,
      ),
];
