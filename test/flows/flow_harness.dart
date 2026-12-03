import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/repository.dart';

/// A Dubai wall-clock moment as the instant it is. 12:00 by default, so a
/// date is never near a day edge unless a test asks for it.
DateTime dubai(int y, int m, int d, [int h = 12, int min = 0]) =>
    DateTime.utc(y, m, d, h, min).subtract(dubaiOffset);

/// One person's app, the way production wires it: the real provider graph
/// over an in-memory ledger, with the clock pinned. Flow tests drive this the
/// way a screen does (through providers) and then read back through every
/// provider a screen reads, so a journey that files data under one key and
/// reads it under another fails here.
class Flow {
  Flow._(this.db, this.c, this._now);
  final PulseDatabase db;
  final ProviderContainer c;
  DateTime _now;

  DateTime get now => _now;

  /// Moves the app's clock (as time passing, or a new day opening the app).
  /// Providers that were already read are rebuilt, as a fresh app open would.
  void setNow(DateTime t) {
    _now = t;
    AppClock.source = () => _now;
    c.invalidate(repositoryProvider);
    c.invalidate(budgetPlanServiceProvider);
    c.invalidate(budgetMonthProvider);
  }

  CalDate get today => toDubaiDate(_now);

  /// Opens the app at [now] (Dubai wall clock via [dubai]). [payday] is set
  /// the way Settings does; null leaves it to be worked out.
  static Future<Flow> open({
    required DateTime now,
    int? payday,
    Future<void> Function(Flow f)? seed,
    List<Override> overrides = const [],
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await CatalogService(
      db: db,
      bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
    ).loadBundled();
    final c = ProviderContainer(
      overrides: [
        databaseHolderProvider.overrideWith(() => DatabaseHolder(db)),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        ...overrides,
      ],
    );
    addTearDown(c.dispose);
    final prev = AppClock.source;
    AppClock.source = () => now;
    addTearDown(() => AppClock.source = prev);
    final f = Flow._(db, c, now);
    if (payday != null) await f.repo.setPayCycleDay(payday);
    if (seed != null) await seed(f);
    return f;
  }

  /// Wraps a container opened some other way (a restored phone) so it can be
  /// read like any other.
  factory Flow.adopt(ProviderContainer c) =>
      Flow._(c.read(localDatabaseProvider)!, c, AppClock.now());

  PulseRepository get repo => c.read(repositoryProvider);

  Future<SpendCategory> category(String id) async {
    final all = [...SpendCategory.defaults, ...await repo.categories()];
    return all.firstWhere((x) => x.id == id);
  }

  /// A payment on the ledger, like the manual "+" does.
  Future<Transaction> spend(
    String merchant,
    double amount,
    String category, {
    DateTime? at,
  }) async {
    final t = await repo.addManualTransaction(
      merchant: merchant,
      amount: amount,
      category: await this.category(category),
      date: at,
    );
    refresh();
    return t;
  }

  /// What the screens do after any change to the ledger.
  void refresh() {
    for (final p in [
      transactionsProvider,
      budgetProvider,
      budgetPlanProvider,
      currentFlexPlanProvider,
      safeToSpendProvider,
      cashflowProvider,
    ]) {
      c.invalidate(p);
    }
  }
}

/// Everything a person reads off the main screens, as plain values, so two
/// states of the app (before and after a backup restore, or two routes to the
/// same screen) can be compared with `expect(a, equals(b))`.
extension FlowSnapshot on Flow {
  Future<Map<String, Object?>> snapshot() async {
    c.invalidate(payCycleProvider);
    final tab = await c.read(budgetPlanProvider.future);
    final home = await c.read(currentFlexPlanProvider.future);
    final overview = await c.read(budgetProvider.future);
    final safe = await c.read(safeToSpendProvider.future);
    final cash = await c.read(cashflowProvider.future);
    final txs = await c.read(transactionsProvider.future);
    final cards = await c.read(myCardsProvider.future);
    final assets = await c.read(assetsProvider.future);
    final worth = await c.read(netWorthProvider.future);
    final groups = await c.read(splitGroupsProvider.future);
    return {
      'payday': (await c.read(payCycleProvider.future)).payday,
      'tabMonth': tab.month,
      'tabPlanned': tab.plannedMinor,
      'tabSpent': tab.spentMinor,
      'homePlanned': home.plannedMinor,
      'homeSpent': home.spentMinor,
      'overviewPlanned': overview.planned,
      'overviewSpent': overview.spent,
      'safeBudgetLeft': safe.budgetLeft,
      'cashSpendThisMonth': cash.months.last.spend,
      'cashBalance': cash.balanceNow,
      'transactions': [
        for (final t in txs)
          '${t.id}|${t.merchant}|${t.amount}|${t.category.id}|${t.date.toUtc().toIso8601String()}',
      ],
      'cards': [for (final k in cards) '${k.name}|${k.last4}|${k.totalDue}'],
      'assets': [for (final a in assets) '${a.name}|${a.value}'],
      'netWorth': worth.total,
      'splits': [
        for (final g in groups)
          '${g.name}|${g.members.length}|${g.expenses.map((e) => '${e.title}:${e.amount}').join(',')}',
      ],
    };
  }
}
