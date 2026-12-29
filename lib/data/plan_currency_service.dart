/// Converts budgets, goals and salary when the home currency changes (#631).
///
/// The figures are plain numbers in the home currency, so a switch converts
/// them at the day's rate, after the person confirms what changes. Safety:
///
/// * One transaction: every budget, goal and salary figure, the
///   [plansCurrencyKey] marker and a switch journal are written together. A
///   failure (or the app being killed) part way leaves everything as it was.
/// * Never twice: the conversion starts from the ledger's [plansCurrencyKey]
///   (the currency its figures are in), so once converted there is nothing
///   left to convert to that currency.
/// * Killed after the transaction: the journal says "converted" until the
///   home currency is saved too. The next start finishes the switch
///   ([resumePlanCurrencySwitch]) and converts nothing again.
/// * Straight back: switching back at the same rate restores the exact
///   figures for anything not edited since.
///
/// No schema change: the marker and journal are rows in the settings table.
library;

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/kv_store.dart';
import '../capture/providers.dart' show kvStoreProvider;
import '../core/currency/home_currency.dart';
import '../core/demo/demo_gate.dart';
import '../core/engine/budget_moves.dart' show MoveScope;
import '../core/engine/plan_currency.dart';
import '../core/engine/prices.dart';
import '../core/engine/salary_sorter.dart' show SalaryPlan, SortLine;
import '../core/env/env.dart';
import 'goal_models.dart';
import 'home_currency_providers.dart';
import 'local/budget_plan_store.dart';
import 'local/database.dart';
import 'local/goal_store.dart';
import 'local/ids.dart';
import 'models.dart' show ManualSalary;
import 'providers.dart' show localDatabaseProvider;
import 'salary_sorter.dart' show SalaryPlans, salaryPlansKey;

/// Settings row: the currency this ledger's budgets, goals and salary are
/// in. Missing for a ledger never switched: its figures are in the home
/// currency.
const plansCurrencyKey = 'plans.currency';

/// Settings row: the last conversion (see [PlanSwitchJournal]).
const planSwitchJournalKey = 'plans.currency.switch';

/// Settings row the typed salary lives in (the repository's `salary.manual`).
const manualSalarySettingKey = 'salary.manual';

/// What the last conversion did, kept so an interrupted switch can be
/// finished and a switch straight back can restore exact figures.
class PlanSwitchJournal {
  const PlanSwitchJournal({
    required this.id,
    required this.from,
    required this.to,
    required this.rate,
    required this.at,
    required this.done,
    this.pairs = const {},
    this.salaryPlansJson,
  });

  final String id, from, to;
  final double rate;
  final DateTime at;

  /// False from the transaction until the home currency is saved too.
  final bool done;

  /// key -> [before, after] for every value converted.
  final Map<String, List<int>> pairs;

  /// The saved salary plans as converted, written to the phone's key-value
  /// store once the transaction is in (null when there were none).
  final String? salaryPlansJson;

  PlanSwitchJournal finished() => PlanSwitchJournal(
    id: id,
    from: from,
    to: to,
    rate: rate,
    at: at,
    done: true,
    pairs: pairs,
  );

  String encode() => jsonEncode({
    'id': id,
    'from': from,
    'to': to,
    'rate': rate,
    'at': at.toUtc().toIso8601String(),
    'state': done ? 'done' : 'converted',
    'pairs': pairs,
    'salaryPlans': ?salaryPlansJson,
  });

  static PlanSwitchJournal? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map;
      final pairs = <String, List<int>>{};
      if (m['pairs'] case final Map p) {
        for (final e in p.entries) {
          final v = e.value;
          if (v is List && v.length == 2 && v.every((x) => x is int)) {
            pairs['${e.key}'] = [v[0] as int, v[1] as int];
          }
        }
      }
      return PlanSwitchJournal(
        id: m['id'] as String,
        from: m['from'] as String,
        to: m['to'] as String,
        rate: (m['rate'] as num).toDouble(),
        at: DateTime.parse(m['at'] as String),
        done: m['state'] == 'done',
        pairs: pairs,
        salaryPlansJson: m['salaryPlans'] as String?,
      );
    } on Object {
      return null;
    }
  }
}

/// What a switch would do, for the confirm sheet.
class PlanSwitchPreview {
  const PlanSwitchPreview({
    required this.from,
    required this.to,
    required this.before,
    this.rate,
    this.rateAt,
    this.rateFresh = false,
    this.conversion,
    this.changes = const [],
    this.restored = false,
    this.journalState,
  });

  /// The currency the figures are in now, and the one they move to.
  final String from, to;
  final PlanFigures before;

  /// Units of [to] per unit of [from]; null when there is no rate.
  final double? rate;

  /// When the rate was saved on the phone.
  final DateTime? rateAt;

  /// The rate is a live one from the last day.
  final bool rateFresh;
  final PlanConversion? conversion;
  final List<PlanChange> changes;

  /// Switching straight back: untouched figures return exactly.
  final bool restored;

  /// The switch journal as it was when this was worked out ([_journalState]),
  /// so applying it after another switch went through is refused.
  final String? journalState;

  bool get nothingToConvert => from == to || before.isEmpty;
  bool get noRate => !nothingToConvert && rate == null;
}

/// The figures changed between the confirm sheet and applying it (a sync or
/// another screen wrote meanwhile). Nothing was applied.
class PlanChangedError implements Exception {
  const PlanChangedError();
  @override
  String toString() => 'Plans changed while the switch was being confirmed';
}

/// Reads, converts and writes the plans of one ledger.
class PlanCurrencyService {
  PlanCurrencyService(this.db, this.kv, {DateTime Function()? clock})
    : budgets = LocalBudgetPlanStore(db),
      goals = LocalGoalStore(db),
      _clock = clock ?? DateTime.now;

  final PulseDatabase db;
  final KvStore kv;
  final LocalBudgetPlanStore budgets;
  final LocalGoalStore goals;
  final DateTime Function() _clock;

  /// The currency this ledger's figures are in: [home], except while a
  /// conversion is in and the home currency is not saved yet (the journal
  /// is open), when it is the currency they were converted to.
  ///
  /// Only an open journal can make the two differ. A marker left behind any
  /// other way (a home currency write lost after a plain switch, a restored
  /// backup) never decides: the figures were typed while [home] showed, so
  /// trusting the marker would relabel them on the next switch.
  Future<String> plansCurrency(String home) async {
    final j = await journal();
    if (j != null && !j.done) {
      final v = (await db.setting(plansCurrencyKey))?.trim().toUpperCase();
      return v == null || v.isEmpty ? j.to : v;
    }
    return home.toUpperCase();
  }

  Future<PlanSwitchJournal?> journal() async =>
      PlanSwitchJournal.decode(await db.setting(planSwitchJournalKey));

  /// Everything a switch converts, as stored now. Salary plans are only read
  /// when their stored currency is [from] (or not stamped yet).
  Future<PlanFigures> read(String from) async {
    final (cats, limits, moves, gs, contribs, salary, plans) = await (
      budgets.categories(),
      budgets.limits(),
      budgets.moves(),
      goals.goals(),
      goals.contributions(),
      _salary(),
      _salaryPlans(),
    ).wait;
    final byGoal = <String, List<PlanContribution>>{};
    for (final c in contribs) {
      byGoal
          .putIfAbsent(c.goalId, () => [])
          .add(PlanContribution(c.id, c.amountMinor));
    }
    final plansCcy = plans?.currency ?? from;
    return PlanFigures(
      limits: [
        for (final l in limits)
          if (l.limitMinor != 0) PlanLimit(l.categoryId, l.month, l.limitMinor),
      ],
      categories: [
        for (final c in cats)
          if (c.cycleCostMinor != 0 || c.rolloverStartMinor != 0)
            PlanCategoryMoney(
              c.id,
              cycleCostMinor: c.cycleCostMinor,
              cycleMonths: c.cycleMonths,
              openMinor: c.rolloverStartMinor,
            ),
      ],
      // Joint moves belong to the household's shared limits: not ours to
      // convert.
      moves: [
        for (final m in moves)
          if (m.scope == MoveScope.mine && m.amountMinor != 0)
            PlanMove(m.id, m.month, m.amountMinor),
      ],
      goals: [
        for (final g in gs)
          PlanGoal(
            id: g.id,
            name: g.name,
            kind: g.kind,
            targetMinor: g.targetMinor,
            startMinor: g.startMinor,
            monthlyMinor: g.monthlyMinor,
            linked: g.linkedRef != null,
            contributions: byGoal[g.id] ?? const [],
          ),
      ],
      salaryMinor: salary?.amountMinor,
      salaryPlans: [
        if (plans != null && plansCcy.toUpperCase() == from.toUpperCase())
          for (final p in plans.plans.values)
            PlanSalaryPlan(p.key, p.salaryMinor, [
              for (final l in p.lines)
                PlanSalaryLine(l.id, l.amountMinor, l.suggestedMinor),
            ]),
      ],
    );
  }

  Future<ManualSalary?> _salary() async {
    final raw = await db.setting(manualSalarySettingKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return ManualSalary.fromJson(jsonDecode(raw) as Map);
    } on Object {
      return null;
    }
  }

  Future<SalaryPlans?> _salaryPlans() async {
    try {
      final raw = await kv.read(salaryPlansKey);
      if (raw == null || raw.isEmpty) return null;
      return SalaryPlans.fromJson(jsonDecode(raw));
    } on Object {
      return null;
    }
  }

  /// What switching from [home] to [to] would change. [month] is the budget
  /// month the sheet lists limits for; [categoryLabel] names a category.
  Future<PlanSwitchPreview> preview({
    required String home,
    required String to,
    required PriceBook book,
    required String month,
    required String Function(String id) categoryLabel,
  }) async {
    final journalState = _journalState(await journal());
    final from = await plansCurrency(home);
    final target = to.toUpperCase();
    final before = from == target ? const PlanFigures() : await read(from);
    if (from == target || before.isEmpty) {
      return PlanSwitchPreview(from: from, to: target, before: before);
    }
    final rate = book.fxTo(from, target);
    if (rate == null || rate <= 0) {
      return PlanSwitchPreview(from: from, to: target, before: before);
    }
    final (at, fresh) = rateFreshness(book, from, target, _clock());
    final restore = await _restoreFor(from, target, rate);
    final conv = convertPlans(before, rate, restore: restore);
    return PlanSwitchPreview(
      from: from,
      to: target,
      before: before,
      rate: rate,
      rateAt: at,
      rateFresh: fresh,
      conversion: conv,
      restored: restore.isNotEmpty,
      journalState: journalState,
      changes: planChanges(
        before,
        conv.after,
        month: month,
        categoryLabel: categoryLabel,
      ),
    );
  }

  Future<Map<String, List<int>>> _restoreFor(
    String from,
    String to,
    double rate,
  ) async {
    final j = await journal();
    if (j == null || j.from != to || j.to != from) return const {};
    return isInverseRate(rate, j.rate) ? j.pairs : const {};
  }

  /// Applies [p] in one transaction, then brings the saved salary plans in
  /// line. The caller then saves the home currency and calls [finish].
  /// Throws [PlanChangedError] (applying nothing) when the figures are not
  /// what the person confirmed.
  Future<void> apply(PlanSwitchPreview p) async {
    final rate = p.rate;
    if (p.nothingToConvert || rate == null) return;
    final journal = await db.transaction(() async {
      // Another switch went through since the preview: the figures are not
      // the ones the person saw.
      if (_journalState(await this.journal()) != p.journalState) {
        throw const PlanChangedError();
      }
      final before = await read(p.from);
      final conv = convertPlans(
        before,
        rate,
        restore: p.restored ? await _restoreFor(p.from, p.to, rate) : const {},
      );
      if (!_samePairs(conv.pairs, p.conversion!.pairs)) {
        throw const PlanChangedError();
      }
      await _write(before, conv.after);
      final j = PlanSwitchJournal(
        id: newId('fx_'),
        from: p.from,
        to: p.to,
        rate: rate,
        at: _clock().toUtc(),
        done: false,
        pairs: conv.pairs,
        salaryPlansJson: await _convertedSalaryPlans(conv.after, p.to),
      );
      await db.putSetting(plansCurrencyKey, p.to);
      await db.putSetting(planSwitchJournalKey, j.encode());
      return j;
    });
    await _writeSalaryPlans(kv, journal);
  }

  /// Marks the switch finished, once the home currency is saved. When the
  /// phone did not keep the choice (storage failed), the journal stays open
  /// and the next start saves it ([resumePlanCurrencySwitch]).
  Future<void> finish() async {
    final j = await journal();
    if (j == null || j.done) return;
    String? saved;
    try {
      saved = await kv.read(HomeCurrencyController.storageKey);
    } on Object {
      saved = null;
    }
    if (saved?.toUpperCase() != j.to) return;
    await db.putSetting(planSwitchJournalKey, j.finished().encode());
  }

  Future<void> _write(PlanFigures before, PlanFigures after) async {
    for (var i = 0; i < after.limits.length; i++) {
      final a = after.limits[i];
      if (a.minor == before.limits[i].minor) continue;
      await budgets.saveLimit(a.categoryId, a.month, a.minor);
    }
    final cats = {for (final c in await budgets.categories()) c.id: c};
    for (final a in after.categories) {
      final c = cats[a.id];
      if (c == null) continue;
      await budgets.saveCategoryPlan(
        c.copyWith(
          cycleCostMinor: a.cycleCostMinor,
          rolloverStartMinor: a.openMinor,
        ),
      );
    }
    for (final m in after.moves) {
      await (db.update(db.budgetMoves)..where((t) => t.id.equals(m.id))).write(
        BudgetMovesCompanion(amountMinor: Value(m.minor)),
      );
    }
    final records = {for (final g in await goals.goals()) g.id: g};
    final contribs = {for (final c in await goals.contributions()) c.id: c};
    for (final a in after.goals) {
      final g = records[a.id];
      if (g == null) continue;
      await goals.saveGoal(
        g.copyWith(
          targetMinor: a.targetMinor,
          startMinor: a.startMinor,
          monthlyMinor: a.monthlyMinor,
        ),
      );
      for (final c in a.contributions) {
        final old = contribs[c.id];
        if (old == null || old.amountMinor == c.minor) continue;
        await goals.saveContribution(
          GoalContribution(
            id: old.id,
            goalId: old.goalId,
            amountMinor: c.minor,
            date: old.date,
            note: old.note,
          ),
        );
      }
    }
    if (after.salaryMinor case final s?) {
      final cur = await _salary();
      if (cur != null) {
        await db.putSetting(
          manualSalarySettingKey,
          jsonEncode(cur.copyWith(amountMinor: s).toJson()),
        );
      }
    }
  }

  Future<String?> _convertedSalaryPlans(PlanFigures after, String to) async {
    final saved = await _salaryPlans();
    if (saved == null || after.salaryPlans.isEmpty) return null;
    final byKey = {for (final p in after.salaryPlans) p.key: p};
    final plans = <String, SalaryPlan>{};
    for (final e in saved.plans.entries) {
      final p = e.value;
      final a = byKey[p.key];
      if (a == null) {
        plans[e.key] = p;
        continue;
      }
      final lines = {for (final l in a.lines) l.id: l};
      plans[e.key] = SalaryPlan(
        key: p.key,
        salaryMinor: a.salaryMinor,
        salaryOn: p.salaryOn,
        nextPayday: p.nextPayday,
        savedAt: p.savedAt,
        lines: [
          for (final l in p.lines)
            SortLine(
              id: l.id,
              bucket: l.bucket,
              title: l.title,
              amountMinor: lines[l.id]?.minor ?? l.amountMinor,
              dueOn: l.dueOn,
              suggestedMinor: lines[l.id]?.suggestedMinor ?? l.suggestedMinor,
              done: l.done,
            ),
        ],
      );
    }
    return jsonEncode(
      SalaryPlans(
        plans: plans,
        dismissed: saved.dismissed,
        currency: to,
      ).toJson(),
    );
  }
}

/// Which switch the journal records and whether it is finished.
String? _journalState(PlanSwitchJournal? j) =>
    j == null ? null : '${j.id}|${j.done}';

bool _samePairs(Map<String, List<int>> a, Map<String, List<int>> b) {
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    final o = b[e.key];
    if (o == null || o[0] != e.value[0] || o[1] != e.value[1]) return false;
  }
  return true;
}

/// Writes the journal's converted salary plans to [kv], unless they are
/// already in its target currency.
Future<void> _writeSalaryPlans(KvStore kv, PlanSwitchJournal j) async {
  final json = j.salaryPlansJson;
  if (json == null) return;
  try {
    final raw = await kv.read(salaryPlansKey);
    final cur = raw == null || raw.isEmpty
        ? null
        : SalaryPlans.fromJson(jsonDecode(raw)).currency;
    if (cur == j.to) return;
    await kv.write(salaryPlansKey, json);
  } on Object {
    // Best effort: the plan is a convenience, and the next start tries again.
  }
}

/// When the rate between [from] and [to] was saved, and whether it is a live
/// one from the last day. AED's own rate is always 1, so only the other
/// side's quote counts.
(DateTime?, bool) rateFreshness(
  PriceBook book,
  String from,
  String to,
  DateTime now,
) {
  DateTime? at;
  var fresh = true;
  for (final c in {from.toUpperCase(), to.toUpperCase()}) {
    if (c == 'AED') continue;
    final q = book.quote('FX_${c}_AED');
    if (q == null) {
      // USD on the peg: exact, never stale.
      if (c == 'USD') continue;
      fresh = false;
      continue;
    }
    final t = q.quotedAt ?? q.fetchedAt;
    if (at == null || t.isBefore(at)) at = t;
    fresh &= isFreshQuote(q, now);
  }
  return (at, fresh);
}

/// Finishes a switch the app was stopped in the middle of: the figures were
/// converted, the home currency was not saved yet. Writes the converted
/// salary plans and the home currency, marks the journal done and returns
/// the currency to show; null when nothing was pending. Converts nothing.
Future<HomeCurrency?> resumePlanCurrencySwitch(
  PulseDatabase db,
  KvStore kv,
) async {
  final j = PlanSwitchJournal.decode(await db.setting(planSwitchJournalKey));
  if (j == null || j.done) return null;
  final marker = (await db.setting(plansCurrencyKey))?.toUpperCase();
  if (marker != j.to) return null;
  await _writeSalaryPlans(kv, j);
  try {
    await kv.write(HomeCurrencyController.storageKey, j.to);
  } on Object {
    return HomeCurrency.fromCode(j.to);
  }
  await db.putSetting(planSwitchJournalKey, j.finished().encode());
  return HomeCurrency.fromCode(j.to);
}

/// The service for the ledger in use, or null when there is nothing a switch
/// can convert: sample data (no ledger), the demo household, or a demo
/// build, whose budgets and goals are made up and kept in memory.
final planCurrencyServiceProvider = Provider<PlanCurrencyService?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (db == null || Env.demoData || DemoGate.isDemo(db)) return null;
  return PlanCurrencyService(db, ref.watch(kvStoreProvider));
});
