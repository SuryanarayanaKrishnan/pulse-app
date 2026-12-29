import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';

import '../../../integration_test/journeys/journey_driver.dart';
import '../../../integration_test/journeys/wealth_journeys.dart';
import '../journeys/journey_kit.dart';

/// The on-device wealth journeys (integration_test/journeys/wealth_journeys.dart)
/// run here first, in the real app pumped at /wealth with the clock pinned
/// and reminders recorded, so a mistake in a journey shows up before the
/// iPhone simulator run on CI.
class _WidgetDriver extends JourneyDriver {
  _WidgetDriver(this.j);
  final Journey j;

  @override
  WidgetTester get tester => j.tester;

  @override
  ProviderContainer get container => j.app.container;

  @override
  CalDate get today => journeyToday;

  @override
  Future<T> real<T>(Future<T> Function() f) => j.app.real(f);

  @override
  Future<void> settle() => j.settle();

  @override
  Future<bool> until(
    FutureOr<bool> Function() test, {
    Duration max = const Duration(seconds: 15),
  }) async {
    for (var i = 0; i < 20; i++) {
      if (await test()) return true;
      await j.settle(2);
    }
    return await test();
  }

  @override
  Future<void> go(String location) => j.app.go(location);

  @override
  Future<bool> reveal(Finder f) async {
    if (f.evaluate().isEmpty) await j.reveal(f);
    return f.evaluate().isNotEmpty;
  }

  @override
  Future<void> tap(Finder f, String what) async {
    await see(f, what);
    await j.tap(f);
  }

  @override
  Future<void> type(Finder f, String text, String what) async {
    await see(f, what);
    await tester.enterText(f.first, text);
    await j.settle(1);
  }

  @override
  Future<void> see(Finder f, String what) async {
    for (var i = 0; i < 6 && f.evaluate().isEmpty; i++) {
      await j.settle(2);
    }
    if (f.evaluate().isEmpty) await j.reveal(f);
    if (f.evaluate().isEmpty) {
      throw TestFailure('$what was not on screen. Saw: $screen');
    }
  }

  @override
  Future<void> pickToday() => j.pickToday();

  @override
  Future<void> pickDate(CalDate d) => j.pickDate(d);

  @override
  Future<void> confirm(String label) => j.confirm(label);

  @override
  Future<void> back() => j.back();

  @override
  Future<void> hideKeyboard() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await j.settle(1);
  }

  @override
  Future<void> shot(String step) async {}

  @override
  void note(String line) => debugPrint('JOURNEY NOTE: $line');

  @override
  Future<Set<int>> pendingReminderIds() async =>
      j.reminders.scheduled.keys.toSet();

  @override
  String get screen => j.app.visibleText.join(' | ');
}

void main() {
  for (final w in wealthJourneys) {
    testWidgets('${w.id}: ${w.what}', (tester) async {
      await journey(tester, (j) => w.run(_WidgetDriver(j)));
    });
  }

  // With a budget, Home has its total (the budget tile): it must read ₹.
  testWidgets('home_currency_inr with a budget: Home total in ₹', (
    tester,
  ) async {
    await journey(tester, (j) async {
      final db = j.app.db!;
      await j.app.real(
        () => db
            .into(db.budgets)
            .insert(
              BudgetsCompanion.insert(
                id: 'qa-budget',
                categoryId: 'groceries',
                month: '2026-12-01',
                limitMinor: 200000,
              ),
            ),
      );
      invalidateLedgerIn(j.app.container);
      await j.settle();
      final w = wealthJourneys.firstWhere((w) => w.id == 'home_currency_inr');
      await w.run(_WidgetDriver(j));
    });
  });

  // Order must not matter: two journeys back to back in one app, each
  // starting from what the other left.
  testWidgets('journeys leave nothing behind for the next one', (tester) async {
    await journey(tester, (j) async {
      final d = _WidgetDriver(j);
      final start = await netWorth(d);
      for (final w in [wealthJourneys.last, wealthJourneys.first]) {
        await w.run(d);
        expect(await netWorth(d), closeTo(start, 0.01), reason: w.id);
      }
    });
  });
}
