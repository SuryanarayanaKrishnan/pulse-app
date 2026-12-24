import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/providers.dart' show kvStoreProvider;
import '../core/engine/dates.dart';
import '../core/engine/pay_cycle.dart';
import '../core/engine/recurring_plan.dart';
import '../core/engine/salary_sorter.dart';
import '../core/household/household_engine.dart' show billShares;
import '../core/source/payment_source.dart' show cardSourceName;
import '../core/source/payment_source_provider.dart'
    show instalmentPlansProvider;
import '../household/household_providers.dart' show jointDataProvider;
import 'models.dart';
import 'home_currency_providers.dart';
import 'providers.dart';
import 'recurring_providers.dart';

/// Where saved salary plans live on the phone (mirrored into backups).
const salaryPlansKey = 'salary.sorter.plans';

/// A salary credit Pulse saw land, and the payday after it.
class SalaryLanding {
  const SalaryLanding({
    required this.txId,
    required this.amountMinor,
    required this.on,
    required this.nextPayday,
    required this.key,
    this.employer,
  });
  final String txId;
  final int amountMinor;
  final CalDate on, nextPayday;

  /// The budget month the plan is saved under.
  final String key;
  final String? employer;
}

/// The newest salary credit (a real one, not the planned credit Pulse adds
/// for a typed-in salary) whose pay period is still running on [today].
SalaryLanding? latestLanding(
  Iterable<Transaction> txs,
  PayCycleInfo cycle,
  CalDate today,
) {
  Transaction? best;
  for (final t in txs) {
    // In the home currency (#579); the floor stays the AED 500 it was.
    if (!t.isIncome ||
        t.refund ||
        t.excluded ||
        !t.inHome ||
        t.category.id != SpendCategory.salary.id ||
        t.id.startsWith('salary-plan-') ||
        (t.currency == 'AED' && t.amount < 500)) {
      continue;
    }
    if (best == null || t.date.isAfter(best.date)) best = t;
  }
  if (best == null) return null;
  final on = toDubaiDate(best.date);
  if (today < on) return null;
  // Pay often lands a day or two either side of payday: the period it opens
  // is the one a few days on.
  final period = payCycleOn(on.addDays(5), cycle.payday);
  final next = cycle.source == PayCycleSource.calendar
      ? _sameDayNextMonth(on)
      : period.nextStart;
  if (!(today < next)) return null;
  return SalaryLanding(
    txId: best.id,
    amountMinor: (best.homeAmount! * 100).round(),
    on: on,
    nextPayday: next,
    key: period.key,
    employer: best.merchant,
  );
}

CalDate _sameDayNextMonth(CalDate d) {
  final idx = d.year * 12 + d.month; // next month, 0-based
  final y = idx ~/ 12, m = idx % 12 + 1;
  final last = DateTime.utc(y, m + 1, 0).day;
  return CalDate(y, m, d.day > last ? last : d.day);
}

/// Saved plans by key, and the salary days the person waved away.
class SalaryPlans {
  const SalaryPlans({
    this.plans = const {},
    this.dismissed = const {},
    this.currency,
  });
  final Map<String, SalaryPlan> plans;
  final Set<String> dismissed;

  /// The currency the saved amounts are in (the home currency when they were
  /// saved, #631). Null for plans saved before this was kept: those are in
  /// the home currency of the day.
  final String? currency;

  Map<String, Object?> toJson() => {
    'plans': {for (final e in plans.entries) e.key: e.value.toJson()},
    'dismissed': dismissed.toList()..sort(),
    'currency': ?currency,
  };

  static SalaryPlans fromJson(Object? raw) {
    if (raw is! Map) return const SalaryPlans();
    final p = raw['plans'], d = raw['dismissed'], c = raw['currency'];
    return SalaryPlans(
      currency: c is String && c.isNotEmpty ? c : null,
      plans: {
        if (p is Map)
          for (final e in p.entries) '${e.key}': ?SalaryPlan.fromJson(e.value),
      },
      dismissed: {
        if (d is List)
          for (final k in d) '$k',
      },
    );
  }
}

class SalaryPlansController extends AsyncNotifier<SalaryPlans> {
  @override
  Future<SalaryPlans> build() async {
    // Read again after a home currency switch, which converts the saved
    // plans in storage (#631).
    ref.watch(homeCurrencyProvider);
    try {
      final raw = await ref.read(kvStoreProvider).read(salaryPlansKey);
      if (raw == null || raw.isEmpty) return const SalaryPlans();
      return SalaryPlans.fromJson(jsonDecode(raw));
    } on Object {
      return const SalaryPlans();
    }
  }

  SalaryPlans get _cur => state.value ?? const SalaryPlans();

  Future<void> _save(SalaryPlans s) async {
    state = AsyncData(s);
    try {
      await ref
          .read(kvStoreProvider)
          .write(salaryPlansKey, jsonEncode(s.toJson()));
    } on Object {
      // A convenience: the plan still applies this session.
    }
  }

  /// Saves [plan] as its month's plan. Only the last 6 months are kept.
  Future<void> save(SalaryPlan plan) {
    final plans = {..._cur.plans, plan.key: plan};
    final keys = plans.keys.toList()..sort();
    for (final k in keys.take(keys.length > 6 ? keys.length - 6 : 0)) {
      plans.remove(k);
    }
    return _save(
      SalaryPlans(
        plans: plans,
        dismissed: _cur.dismissed,
        currency: ref.read(homeCurrencyProvider).code,
      ),
    );
  }

  /// Hides the salary-day prompt for [key] (the plan stays one tap away).
  Future<void> dismiss(String key) => _save(
    SalaryPlans(
      plans: _cur.plans,
      currency: _cur.currency,
      dismissed: ({
        ..._cur.dismissed,
        key,
      }.toList()..sort()).reversed.take(6).toSet(),
    ),
  );
}

final salaryPlansProvider =
    AsyncNotifierProvider<SalaryPlansController, SalaryPlans>(
      SalaryPlansController.new,
    );

/// The salary that landed this pay period, if any.
final salaryLandingProvider = FutureProvider<SalaryLanding?>((ref) async {
  final today = ref.watch(todayProvider);
  final (txs, cycle) = await (
    ref.watch(transactionsProvider.future),
    ref.watch(payCycleProvider.future),
  ).wait;
  return latestLanding(txs, cycle, today);
});

/// What Pulse suggests for [landing], from the person's own data: bills and
/// Tabby instalments due before payday, card payments due, and each goal's
/// monthly amount.
Future<SalaryPlan> suggestPlan(Ref ref, SalaryLanding landing) async {
  final today = ref.read(todayProvider);
  final (series, charges, choices, cards, goals, plans) = await (
    ref.watch(recurringSeriesProvider.future),
    ref.watch(recurringChargesProvider.future),
    ref.watch(recurringChoicesProvider.future),
    ref.watch(myCardsProvider.future),
    ref.watch(goalsProvider.future),
    ref.watch(instalmentPlansProvider.future),
  ).wait;
  final joint = await ref
      .watch(jointDataProvider.future)
      .catchError((_) => null);
  final from = landing.on.addDays(-3);
  bool inWindow(CalDate d) => !(d < from) && d < landing.nextPayday;
  // The salary and goals are in the home currency; household bill shares,
  // Tabby instalments and card dues are kept in AED, so they are converted
  // to match (#639). The same figures for AED.
  final hm = ref.watch(homeMoneyProvider);
  int home(int aedMinor) => hm.minorFrom(aedMinor, 'AED') ?? aedMinor;

  final bills = <DueInput>[];
  for (
    var m = monthStart(landing.on);
    !(landing.nextPayday < m);
    m = monthStart(m.addDays(32))
  ) {
    final month = planMonth(
      series: series,
      charges: charges,
      today: today,
      anyDay: m,
      choices: choices,
      bills: [
        if (joint != null)
          for (final b in joint.bills)
            BillInput(
              b.id,
              b.name,
              b.dueDay,
              home(billShares(b)[joint.me] ?? 0),
            ),
      ],
    );
    for (final i in month.items) {
      if (i.state == RecState.paid || i.kind == RecKind.cardDue) continue;
      if (!inWindow(i.dueOn)) continue;
      bills.add(
        DueInput('${i.id}@${i.dueOn.toIso()}', i.title, i.dueOn, i.amountMinor),
      );
    }
  }
  for (final p in plans) {
    for (var n = 0; n < p.items.length; n++) {
      final it = p.items[n];
      if (it.paid || !inWindow(it.dueOn)) continue;
      bills.add(
        DueInput(
          'tabby:${p.id}:$n',
          'Tabby · ${p.merchant} (${n + 1} of ${p.items.length})',
          it.dueOn,
          home(it.amountMinor),
        ),
      );
    }
  }
  return sortSalary(
    key: landing.key,
    salaryMinor: landing.amountMinor,
    salaryOn: landing.on,
    nextPayday: landing.nextPayday,
    bills: bills,
    cardDues: [
      for (final c in cards)
        if (c.hasDueDate && c.totalDue > 0 && inWindow(toDubaiDate(c.dueDate)))
          DueInput(
            'card:${c.id}',
            cardSourceName(c),
            toDubaiDate(c.dueDate),
            home((c.totalDue * 100).round()),
          ),
    ],
    goals: [
      for (final g in goals)
        if (!g.state.done && !g.record.paused && g.plannedMinor > 0)
          GoalInputLine('goal:${g.id}', g.record.name, g.plannedMinor),
    ],
  );
}

/// This pay period's salary plan: the saved one, else Pulse's suggestion.
class SalarySorterState {
  const SalarySorterState({
    required this.landing,
    required this.plan,
    required this.dismissed,
  });
  final SalaryLanding landing;
  final SalaryPlan plan;
  final bool dismissed;
}

final salarySorterProvider = FutureProvider<SalarySorterState?>((ref) async {
  final landing = await ref.watch(salaryLandingProvider.future);
  if (landing == null) return null;
  final saved = await ref.watch(salaryPlansProvider.future);
  return SalarySorterState(
    landing: landing,
    plan: saved.plans[landing.key] ?? await suggestPlan(ref, landing),
    dismissed: saved.dismissed.contains(landing.key),
  );
});
