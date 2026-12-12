import '../core/engine/budget_suggest.dart';
import '../core/engine/sheet_import.dart';
import 'budget_plan_service.dart';
import 'models.dart';
import 'repository.dart';

/// Where one of the sheet's labels ends up.
sealed class ImportTarget {
  const ImportTarget();
}

/// One of Pulse's (or the user's existing) categories.
class ExistingTarget extends ImportTarget {
  const ExistingTarget(this.category);
  final SpendCategory category;
}

/// A new category with the sheet's own name, so nothing is merged away.
class NewTarget extends ImportTarget {
  const NewTarget(this.name);
  final String name;
}

class SkipTarget extends ImportTarget {
  const SkipTarget();
}

class LabelMapping {
  LabelMapping(this.label, this.target, {required this.sure});
  final SheetLabel label;
  ImportTarget target;

  /// Matched on the category's own name or an alias, not a guess.
  final bool sure;
}

class ImportResult {
  const ImportResult({
    required this.limitsSet,
    required this.categoriesCreated,
    required this.transactionsAdded,
    required this.transactionsSkipped,
    this.splitsKept = 0,
    this.peopleFound = 0,
    this.methodsFound = 0,
  });
  final int limitsSet,
      categoriesCreated,
      transactionsAdded,
      transactionsSkipped;

  /// Preserved from the sheet, not counted as spending: who-owes-whom
  /// rows, and the people/methods its config tab lists.
  final int splitsKept, peopleFound, methodsFound;
}

/// One payment in the import preview, with what Pulse will do with it.
class ImportPreviewRow {
  const ImportPreviewRow(this.index, this.tx, this.check);

  /// Index for [BudgetImportService.apply]'s `skip` and `force`.
  final int index;
  final ImportedTransaction tx;
  final ImportCheck check;
}

/// Turns a sheet analysis into Pulse categories, monthly limits and history,
/// and applies a suggested budget. The reading itself is in `core/engine`.
class BudgetImportService {
  BudgetImportService({required this.repo, required this.plan});
  final PulseRepository repo;
  final BudgetPlanService plan;

  /// A typical month of spending per category from the ledger, in fils.
  Future<Map<String, int>> historyByCategory() async {
    final pd = await plan.currentPayday();
    final byMonth = BudgetPlanService.spendByMonth(
      await repo.transactions(),
      payday: pd,
    );
    final now = await plan.currentKey();
    // This month is not finished; leave it out.
    return typicalMonthly({
      for (final e in byMonth.entries)
        e.key: {
          for (final m in e.value.entries)
            if (m.key != now) m.key: m.value,
        },
    });
  }

  /// Sets the suggested amounts as monthly limits from [month] on. Without
  /// [month] it is the budget month today falls in, which with a payday is
  /// not always the calendar month (on 2 Dec with payday 25 it is November's):
  /// filing the limits under the calendar month left the current budget empty.
  Future<int> applySuggestion(SuggestedBudget s, [DateTime? month]) async {
    month ??= await plan.currentMonth();
    var n = 0;
    for (final l in s.lines) {
      if (l.amountMinor <= 0) continue;
      await plan.setMonthly(l.categoryId, month, l.amountMinor);
      n++;
    }
    return n;
  }

  /// Default mapping for every label in [a]. With [keepOwnNames] only a label
  /// that is already a category's own name goes to it; every other label becomes a category of
  /// its own, so a detailed sheet keeps its detail.
  Future<List<LabelMapping>> proposeMappings(
    SheetAnalysis a, {
    bool keepOwnNames = false,
  }) async {
    final custom = await repo.categories();
    final byName = {
      for (final c in [...SpendCategory.defaults, ...custom]) _n(c.label): c,
    };
    final out = <LabelMapping>[];
    for (final l in a.orderedLabels) {
      // The exporting app's own category outranks guessing from the
      // merchant name: the user already categorised this history once.
      final filed = l.categoryLabel;
      final own =
          (filed.isEmpty ? null : byName[_n(filed)]) ?? byName[_n(l.label)];
      if (own != null) {
        out.add(LabelMapping(l, ExistingTarget(own), sure: true));
        continue;
      }
      final m =
          (filed.isEmpty ? null : matchCategory(filed, income: l.isIncome)) ??
          matchCategory(l.label, income: l.isIncome);
      final cat = m == null ? null : _defaultById(m.id);
      if (cat != null && !keepOwnNames) {
        out.add(LabelMapping(l, ExistingTarget(cat), sure: m!.exact));
      } else {
        out.add(LabelMapping(l, NewTarget(l.label), sure: false));
      }
    }
    return out;
  }

  static const _otherIncome = SpendCategory(
    'other_income',
    'Other Income',
    kind: CategoryKind.income,
  );
  static SpendCategory? _defaultById(String id) => id == 'other_income'
      ? _otherIncome
      : SpendCategory.defaults.where((c) => c.id == id).firstOrNull;

  static String _n(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Writes the plan: new categories, monthly limits where the amount
  /// changes (a limit carries forward until the next one), and history.
  Future<ImportResult> apply(
    SheetAnalysis a,
    List<LabelMapping> mappings, {
    bool importHistory = true,
    Set<int> skip = const {},
    Set<int> force = const {},
  }) async {
    final (resolved, newCats) = await _resolve(mappings, create: true);

    // Limits: sum the labels that share a category, then write changes only.
    final perCat = <String, Map<String, int>>{};
    for (final m in mappings) {
      final cat = resolved[_k(m.label)];
      if (cat == null || cat.isIncome || cat.isTransfer) continue;
      final sums = perCat.putIfAbsent(cat.id, () => {});
      m.label.budget.forEach(
        (month, v) => sums[month] = (sums[month] ?? 0) + v,
      );
    }
    var limits = 0;
    for (final e in perCat.entries) {
      final months = e.value.keys.toList()..sort();
      int? prev;
      for (final month in months) {
        final v = e.value[month]!;
        if (v == prev) continue;
        prev = v;
        final y = int.parse(month.substring(0, 4)),
            mo = int.parse(month.substring(5, 7));
        await plan.setMonthly(e.key, DateTime(y, mo), v);
        limits++;
      }
    }

    // History: ledger payments, or a grid's Actual rows as one entry per month.
    var added = 0, skipped = 0;
    if (importHistory) {
      final txs = _history(a, mappings, resolved);
      added = await repo.importTransactions(txs, skip: skip, force: force);
      skipped = txs.length - added;
    }
    return ImportResult(
      limitsSet: limits,
      categoriesCreated: newCats,
      transactionsAdded: added,
      transactionsSkipped: skipped,
      splitsKept: a.splits.length,
      peopleFound: a.people.length,
      methodsFound: a.methods.length,
    );
  }

  /// Every payment the import would bring in, each with what Pulse would do
  /// with it ("new", "already in Pulse", "imported before"), without
  /// writing anything. Row indexes match [apply]'s `skip` and `force`.
  Future<List<ImportPreviewRow>> previewHistory(
    SheetAnalysis a,
    List<LabelMapping> mappings,
  ) async {
    final (resolved, _) = await _resolve(mappings, create: false);
    final txs = _history(a, mappings, resolved);
    final checks = await repo.checkImport(txs);
    return [
      for (var i = 0; i < txs.length; i++)
        ImportPreviewRow(i, txs[i], checks[i]),
    ];
  }

  /// Label → category. With [create] false (the preview), a category that
  /// does not exist yet stands in under a temporary id and nothing is saved.
  Future<(Map<String, SpendCategory>, int)> _resolve(
    List<LabelMapping> mappings, {
    required bool create,
  }) async {
    final created = <String, SpendCategory>{};
    // A "new" category whose name already exists (a second import with the
    // same choices) reuses it, so importing twice never makes duplicates.
    for (final c in await repo.categories()) {
      if (c.custom) created.putIfAbsent(_n(c.label), () => c);
    }
    final resolved = <String, SpendCategory>{};
    var newCats = 0;
    for (final m in mappings) {
      final t = m.target;
      if (t is SkipTarget) continue;
      if (t is ExistingTarget) {
        resolved[_k(m.label)] = t.category;
      } else if (t is NewTarget) {
        final name = t.name.trim();
        final kind = m.label.isIncome
            ? CategoryKind.income
            : CategoryKind.expense;
        var c = created[_n(name)];
        if (c == null) {
          c = create
              ? await repo.createCategory(name: name, kind: kind)
              : SpendCategory.custom('new:${_n(name)}', name, kind: kind);
          created[_n(name)] = c;
          newCats++;
        }
        resolved[_k(m.label)] = c;
      }
    }
    return (resolved, newCats);
  }

  List<ImportedTransaction> _history(
    SheetAnalysis a,
    List<LabelMapping> mappings,
    Map<String, SpendCategory> resolved,
  ) {
    final txs = <ImportedTransaction>[];
    for (final t in a.transactions) {
      final cat = resolved[_n(t.label)];
      if (cat == null) continue;
      txs.add(
        ImportedTransaction(
          date: t.date,
          merchant: t.note.isNotEmpty ? '${t.label} · ${t.note}' : t.label,
          amountMinor: t.minor,
          category: cat,
          isIncome: t.isIncome || cat.isIncome,
          currency: t.currency,
          note: [
            if (t.note.isNotEmpty) t.note,
            if (t.method.isNotEmpty) 'Method: ${t.method}',
            if (t.splitId.isNotEmpty) 'Split: ${t.splitId}',
            if (t.source.isNotEmpty) 'Source: ${t.source}',
          ].join(' · '),
        ),
      );
    }
    for (final m in mappings) {
      final cat = resolved[_k(m.label)];
      if (cat == null) continue;
      m.label.actual.forEach((month, v) {
        if (v <= 0) return;
        final y = int.parse(month.substring(0, 4)),
            mo = int.parse(month.substring(5, 7));
        txs.add(
          ImportedTransaction(
            date: DateTime(y, mo, 15),
            merchant: '${m.label.label} (from your sheet)',
            amountMinor: v,
            category: cat,
            isIncome: m.label.isIncome || cat.isIncome,
            monthlyTotal: true,
          ),
        );
      });
    }
    return txs;
  }

  static String _k(SheetLabel l) => _n(l.label);
}
