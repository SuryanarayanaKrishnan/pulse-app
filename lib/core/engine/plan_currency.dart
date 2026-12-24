/// Converting the person's own plans when the home currency changes (#631).
///
/// Budgets, goals and the typed salary are stored as plain numbers in the
/// home currency. A switch from AED to INR (or back) converts them at the
/// day's rate after one confirm, so AED 11,700 planned becomes about
/// ₹2,75,294 planned and never "₹11,700". Pure Dart, no I/O: the data layer
/// reads the figures, this works out the new ones and what the confirm sheet
/// lists, and the data layer writes them in one transaction.
///
/// Rounding: amounts the person plans (budget limits, yearly bill costs,
/// money moved between categories, goal targets and monthly amounts, the
/// typed salary) go to whole units; money that really exists (saved so far,
/// goal contributions, a rollover opening balance, saved salary plans) keeps
/// fils or paise. Whether a goal is reached is never changed by rounding.
library;

import 'goals.dart' show GoalKind;

/// One budget limit row: [categoryId] planned [minor] from [month] on.
class PlanLimit {
  const PlanLimit(this.categoryId, this.month, this.minor);
  final String categoryId, month;
  final int minor;
  String get key => 'limit|$categoryId|$month';
}

/// A category's own money: the cost of a yearly (non-monthly) bill and the
/// opening balance a rollover started with.
class PlanCategoryMoney {
  const PlanCategoryMoney(
    this.id, {
    this.cycleCostMinor = 0,
    this.cycleMonths = 12,
    this.openMinor = 0,
  });
  final String id;
  final int cycleCostMinor, openMinor;

  /// How often the bill comes round (not converted).
  final int cycleMonths;
}

/// An amount moved between two categories in the person's own budget.
class PlanMove {
  const PlanMove(this.id, this.month, this.minor);
  final String id, month;
  final int minor;
}

/// A goal's money, contributions oldest first.
class PlanGoal {
  const PlanGoal({
    required this.id,
    required this.name,
    required this.kind,
    required this.targetMinor,
    required this.startMinor,
    this.monthlyMinor,
    this.linked = false,
    this.contributions = const [],
  });
  final String id, name;
  final GoalKind kind;
  final int targetMinor, startMinor;
  final int? monthlyMinor;

  /// Follows an asset's value, so contributions do not decide progress.
  final bool linked;
  final List<PlanContribution> contributions;

  int get netMinor => contributions.fold(0, (a, c) => a + c.minor);

  /// Saved so far (a savings goal) or still owed (paying something down).
  int get currentMinor =>
      kind == GoalKind.save ? startMinor + netMinor : startMinor - netMinor;

  bool get reached => kind == GoalKind.save
      ? targetMinor > 0 && currentMinor >= targetMinor
      : currentMinor <= targetMinor;

  PlanGoal copyWith({
    int? targetMinor,
    int? startMinor,
    int? monthlyMinor,
    List<PlanContribution>? contributions,
  }) => PlanGoal(
    id: id,
    name: name,
    kind: kind,
    targetMinor: targetMinor ?? this.targetMinor,
    startMinor: startMinor ?? this.startMinor,
    monthlyMinor: monthlyMinor ?? this.monthlyMinor,
    linked: linked,
    contributions: contributions ?? this.contributions,
  );
}

class PlanContribution {
  const PlanContribution(this.id, this.minor);
  final String id;
  final int minor;
}

/// One line of a saved salary plan.
class PlanSalaryLine {
  const PlanSalaryLine(this.id, this.minor, [this.suggestedMinor]);
  final String id;
  final int minor;
  final int? suggestedMinor;
}

/// A salary plan saved for one budget month.
class PlanSalaryPlan {
  const PlanSalaryPlan(this.key, this.salaryMinor, this.lines);
  final String key;
  final int salaryMinor;
  final List<PlanSalaryLine> lines;
}

/// Everything a switch converts.
class PlanFigures {
  const PlanFigures({
    this.limits = const [],
    this.categories = const [],
    this.moves = const [],
    this.goals = const [],
    this.salaryMinor,
    this.salaryPlans = const [],
  });
  final List<PlanLimit> limits;
  final List<PlanCategoryMoney> categories;
  final List<PlanMove> moves;
  final List<PlanGoal> goals;

  /// The salary typed in by hand (one payday's pay), if any.
  final int? salaryMinor;
  final List<PlanSalaryPlan> salaryPlans;

  /// True when there is nothing a switch would change.
  bool get isEmpty =>
      limits.every((l) => l.minor == 0) &&
      categories.every((c) => c.cycleCostMinor == 0 && c.openMinor == 0) &&
      moves.every((m) => m.minor == 0) &&
      goals.isEmpty &&
      (salaryMinor ?? 0) == 0 &&
      salaryPlans.isEmpty;
}

/// [minor] in the new currency, to whole units.
int convertWhole(int minor, double rate) => (minor * rate / 100).round() * 100;

/// [minor] in the new currency, to fils or paise.
int convertMinor(int minor, double rate) => (minor * rate).round();

/// True when [rate] undoes [previous] exactly: switching back the same day,
/// before the rate moved.
bool isInverseRate(double rate, double previous) =>
    (rate * previous - 1).abs() < 1e-9;

/// The new figures and, for every value converted, its old and new amount by
/// a stable key (kept so switching straight back restores exact figures).
class PlanConversion {
  const PlanConversion(this.after, this.pairs);
  final PlanFigures after;

  /// key -> [before, after].
  final Map<String, List<int>> pairs;
}

/// Converts [f] at [rate] (units of the new currency per unit of the old).
///
/// [restore] is the `pairs` of the conversion this one undoes, when the rate
/// is its exact inverse ([isInverseRate]): any value still at what that
/// conversion set goes back to exactly what it was, so AED to INR and
/// straight back leaves every untouched budget, goal and salary as it was.
/// Anything edited since converts at [rate] like any other value.
PlanConversion convertPlans(
  PlanFigures f,
  double rate, {
  Map<String, List<int>> restore = const {},
}) {
  final pairs = <String, List<int>>{};
  int conv(String key, int v, int Function(int, double) round) {
    final back = restore[key];
    final out = back != null && back.length == 2 && back[1] == v
        ? back[0]
        : round(v, rate);
    if (v != 0 || out != 0) pairs[key] = [v, out];
    return out;
  }

  final limits = [
    for (final l in f.limits)
      PlanLimit(l.categoryId, l.month, conv(l.key, l.minor, convertWhole)),
  ];
  final cats = [
    for (final c in f.categories)
      PlanCategoryMoney(
        c.id,
        cycleCostMinor: conv('cycle|${c.id}', c.cycleCostMinor, convertWhole),
        cycleMonths: c.cycleMonths,
        openMinor: conv('open|${c.id}', c.openMinor, convertMinor),
      ),
  ];
  final moves = [
    for (final m in f.moves)
      PlanMove(m.id, m.month, conv('move|${m.id}', m.minor, convertWhole)),
  ];
  final goals = [
    for (final g in f.goals) _convertGoal(g, rate, restore, pairs),
  ];
  final salary = f.salaryMinor == null
      ? null
      : conv('salary', f.salaryMinor!, convertWhole);
  final plans = [
    for (final p in f.salaryPlans)
      PlanSalaryPlan(
        p.key,
        conv('splan|${p.key}|salary', p.salaryMinor, convertMinor),
        [
          for (final l in p.lines)
            PlanSalaryLine(
              l.id,
              conv('splan|${p.key}|line|${l.id}', l.minor, convertMinor),
              l.suggestedMinor == null
                  ? null
                  : conv(
                      'splan|${p.key}|sugg|${l.id}',
                      l.suggestedMinor!,
                      convertMinor,
                    ),
            ),
        ],
      ),
  ];
  return PlanConversion(
    PlanFigures(
      limits: limits,
      categories: cats,
      moves: moves,
      goals: goals,
      salaryMinor: salary,
      salaryPlans: plans,
    ),
    pairs,
  );
}

String _goalKey(String id, String part) => 'goal|$id|$part';

PlanGoal _convertGoal(
  PlanGoal g,
  double rate,
  Map<String, List<int>> restore,
  Map<String, List<int>> pairs,
) {
  void pair(String key, int before, int after) {
    if (before != 0 || after != 0) pairs[key] = [before, after];
  }

  // Straight back the same day: the whole goal returns to what it was, but
  // only when none of its numbers changed since (a goal is restored whole or
  // converted whole, so its parts always add up).
  List<int>? back(String key, int v) {
    final b = restore[key];
    return b != null && b.length == 2 && b[1] == v ? b : null;
  }

  final tB = back(_goalKey(g.id, 'target'), g.targetMinor);
  final sB = back(_goalKey(g.id, 'start'), g.startMinor);
  final mB = g.monthlyMinor == null
      ? null
      : back(_goalKey(g.id, 'monthly'), g.monthlyMinor!);
  final cB = [
    for (final c in g.contributions) back('contrib|${c.id}', c.minor),
  ];
  final whole =
      restore.isNotEmpty &&
      tB != null &&
      sB != null &&
      (g.monthlyMinor == null || mB != null) &&
      cB.every((b) => b != null);
  if (whole) {
    final out = g.copyWith(
      targetMinor: tB[0],
      startMinor: sB[0],
      monthlyMinor: mB?[0],
      contributions: [
        for (var i = 0; i < g.contributions.length; i++)
          PlanContribution(g.contributions[i].id, cB[i]![0]),
      ],
    );
    _goalPairs(g, out, pair);
    return out;
  }

  // Converted as a running total, so what is saved (or owed) converts as one
  // amount and the parts add up to it exactly.
  final save = g.kind == GoalKind.save;
  final series = [
    g.startMinor,
    for (final c in g.contributions) save ? c.minor : -c.minor,
  ];
  var cum = 0, prev = 0;
  final parts = <int>[];
  for (final v in series) {
    cum += v;
    final r = convertMinor(cum, rate);
    parts.add(r - prev);
    prev = r;
  }
  var start = parts.first;
  final contribs = [
    for (var i = 0; i < g.contributions.length; i++)
      PlanContribution(
        g.contributions[i].id,
        save ? parts[i + 1] : -parts[i + 1],
      ),
  ];
  final target = convertWhole(g.targetMinor, rate);
  var out = g.copyWith(
    targetMinor: target,
    startMinor: start,
    monthlyMinor: g.monthlyMinor == null
        ? null
        : convertWhole(g.monthlyMinor!, rate),
    contributions: contribs,
  );
  // Rounding never reaches a goal that was not reached, or un-reaches one
  // that was: the opening amount takes the few fils or paise of difference.
  if (!g.linked && out.reached != g.reached) {
    final cur = out.currentMinor;
    if (save) {
      start += g.reached ? target - cur : -(cur - target + 1);
    } else {
      start += g.reached ? -(cur - target) : target - cur + 1;
    }
    out = out.copyWith(startMinor: start);
  }
  _goalPairs(g, out, pair);
  return out;
}

void _goalPairs(
  PlanGoal before,
  PlanGoal after,
  void Function(String key, int before, int after) pair,
) {
  pair(_goalKey(before.id, 'target'), before.targetMinor, after.targetMinor);
  pair(_goalKey(before.id, 'start'), before.startMinor, after.startMinor);
  if (before.monthlyMinor != null) {
    pair(
      _goalKey(before.id, 'monthly'),
      before.monthlyMinor!,
      after.monthlyMinor ?? 0,
    );
  }
  for (var i = 0; i < before.contributions.length; i++) {
    pair(
      'contrib|${before.contributions[i].id}',
      before.contributions[i].minor,
      after.contributions[i].minor,
    );
  }
}

/// Which part of the confirm sheet a change is listed under.
enum PlanSection { budget, goals, salary }

/// One figure the confirm sheet shows changing, old and new.
class PlanChange {
  const PlanChange(
    this.section,
    this.key,
    this.label,
    this.beforeMinor,
    this.afterMinor, {
    this.exact = false,
  });
  final PlanSection section;

  /// Stable, for tests and widget keys.
  final String key;
  final String label;
  final int beforeMinor, afterMinor;

  /// Shown with fils or paise (real money), else in whole units.
  final bool exact;
}

/// The limit in force for [cat] in [month]: the latest set at or before it.
PlanLimit? limitInForce(List<PlanLimit> limits, String cat, String month) {
  PlanLimit? best;
  for (final l in limits) {
    if (l.categoryId != cat || l.month.compareTo(month) > 0) continue;
    if (best == null || l.month.compareTo(best.month) > 0) best = l;
  }
  return best;
}

/// What the confirm sheet lists: this budget month's limit per category, a
/// yearly bill's cost, each goal's target, saved so far (or still owed) and
/// monthly amount, the typed salary, and the salary plan saved for [month].
/// Earlier months convert the same way; the sheet says so instead of listing
/// every month.
List<PlanChange> planChanges(
  PlanFigures before,
  PlanFigures after, {
  required String month,
  required String Function(String categoryId) categoryLabel,
}) {
  final out = <PlanChange>[];
  final cats = {for (final l in before.limits) l.categoryId}.toList()
    ..sort((a, b) => categoryLabel(a).compareTo(categoryLabel(b)));
  for (final id in cats) {
    final b = limitInForce(before.limits, id, month);
    final a = limitInForce(after.limits, id, month);
    if (b == null || a == null || b.minor == 0) continue;
    out.add(
      PlanChange(
        PlanSection.budget,
        'limit|$id',
        categoryLabel(id),
        b.minor,
        a.minor,
      ),
    );
  }
  final afterCats = {for (final c in after.categories) c.id: c};
  for (final c in before.categories) {
    final a = afterCats[c.id];
    if (a == null || c.cycleCostMinor == 0) continue;
    out.add(
      PlanChange(
        PlanSection.budget,
        'cycle|${c.id}',
        switch (c.cycleMonths) {
          12 => '${categoryLabel(c.id)}, yearly cost',
          <= 1 => '${categoryLabel(c.id)}, cost each month',
          final n => '${categoryLabel(c.id)}, cost every $n months',
        },
        c.cycleCostMinor,
        a.cycleCostMinor,
      ),
    );
  }
  final afterGoals = {for (final g in after.goals) g.id: g};
  for (final g in before.goals) {
    final a = afterGoals[g.id];
    if (a == null) continue;
    final save = g.kind == GoalKind.save;
    if (g.targetMinor != 0 || save) {
      out.add(
        PlanChange(
          PlanSection.goals,
          'goal|${g.id}|target',
          save ? '${g.name}, goal' : '${g.name}, pay down to',
          g.targetMinor,
          a.targetMinor,
        ),
      );
    }
    if (!g.linked && g.currentMinor != 0) {
      out.add(
        PlanChange(
          PlanSection.goals,
          'goal|${g.id}|current',
          save ? '${g.name}, saved so far' : '${g.name}, still owed',
          g.currentMinor,
          a.currentMinor,
          exact: true,
        ),
      );
    }
    if (g.monthlyMinor != null && g.monthlyMinor != 0) {
      out.add(
        PlanChange(
          PlanSection.goals,
          'goal|${g.id}|monthly',
          '${g.name}, each month',
          g.monthlyMinor!,
          a.monthlyMinor ?? 0,
        ),
      );
    }
  }
  if (before.salaryMinor case final s? when s != 0) {
    out.add(
      PlanChange(
        PlanSection.salary,
        'salary',
        'Salary',
        s,
        after.salaryMinor ?? 0,
      ),
    );
  }
  final afterPlans = {for (final p in after.salaryPlans) p.key: p};
  for (final p in before.salaryPlans) {
    final a = afterPlans[p.key];
    if (a == null || p.key != month) continue;
    out.add(
      PlanChange(
        PlanSection.salary,
        'splan|${p.key}',
        'Salary plan for this month',
        p.salaryMinor,
        a.salaryMinor,
        exact: true,
      ),
    );
  }
  return out;
}
