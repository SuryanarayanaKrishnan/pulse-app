import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/recurring_overrides.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/widgets.dart' show PrimaryButton;
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/data/setup_prefill.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/budgets/budget_setup_screen.dart';
import 'package:pulse/features/onboarding/setup_bills.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';

/// #724: setup asks for rent, loans and money sent home, with the day they
/// go out. All optional. Synthetic only.
void main() {
  const found = DetectedSalary(
    amountMinor: 1500000,
    day: 25,
    lastPaid: CalDate(2026, 11, 25),
    employer: 'Example Co',
  );

  Future<QaApp> open(WidgetTester tester, {double scale = 1}) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 7, 19);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      size: const Size(750, 1334),
      dpr: 2,
      textScale: scale,
      session: SessionController(
        onboarded: true,
        requireSignIn: false,
        store: MemoryKvStore(),
      ),
      location: '/connect',
      overrides: [
        detectedSalaryProvider.overrideWith((ref) async => found),
        setupSubscriptionsProvider.overrideWith((ref) async => const []),
      ],
    );
    final row = find.byKey(const Key('setup-step-salary'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(row);
    await app.settle(2);
    await tester.tap(row);
    await app.settle(8);
    return app;
  }

  Future<void> reach(QaApp app, String key) async {
    await app.tester.dragUntilVisible(
      find.byKey(Key(key)),
      find.byKey(const Key('setup-money-list')),
      const Offset(0, -150),
    );
    await app.tester.ensureVisible(find.byKey(Key(key)));
    await app.settle(2);
  }

  Future<void> tapKey(QaApp app, String key, {int settle = 6}) async {
    await app.tester.tap(find.byKey(Key(key)));
    await app.settle(settle);
  }

  VoidCallback? saveButton(WidgetTester tester) => tester
      .widget<PrimaryButton>(find.byKey(const Key('setup-money-save')))
      .onPressed;

  Future<void> answer(QaApp app) async {
    await tapKey(app, 'setup-money-found-yes');
    await app.tester.enterText(
      find.byKey(const Key('setup-money-balance')),
      '9000',
    );
    await app.settle(2);
  }

  testWidgets('rent and its day are saved, come off once, and feed the '
      'budget', (tester) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      await answer(app);
      expect(saveButton(tester), isNotNull, reason: 'the bills are optional');
      await reach(app, 'setup-bills-open');
      await tapKey(app, 'setup-bills-open');
      await reach(app, 'setup-bill-rent-amount');
      await tester.enterText(
        find.byKey(const Key('setup-bill-rent-amount')),
        '5000',
      );
      await app.settle(2);
      // An amount with no day would be taken off on no date: ask for it.
      expect(find.byKey(const Key('setup-bill-rent-problem')), findsOneWidget);
      expect(saveButton(tester), isNull);
      await tester.enterText(
        find.byKey(const Key('setup-bill-rent-day')),
        '10',
      );
      await app.settle(2);
      expect(find.byKey(const Key('setup-bill-rent-problem')), findsNothing);
      await tapKey(app, 'setup-money-save', settle: 10);

      final saved = app.container.read(recurringOverridesProvider).value;
      final rent = saved!.single;
      expect(rent.categoryId, 'rent');
      expect(rent.amountMinor, 500000);
      expect(rent.nextOn, const CalDate(2026, 12, 10));
      final s = app.container.read(safeToSpendProvider).value!;
      expect(s.bills, 5000);
      expect(s.available, 4000);
      // Build my budget opens next, with the rent as typed.
      expect(find.byType(BudgetSetupScreen), findsOneWidget);
      expect(
        find.textContaining('What you told us', skipOffstage: false),
        findsWidgets,
      );
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('left closed, nothing is saved', (tester) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      await answer(app);
      await tapKey(app, 'setup-money-save', settle: 10);
      final saved = app.container.read(recurringOverridesProvider).value;
      expect(saved, isEmpty);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('fits a small phone at double text size', (tester) async {
    final app = await open(tester, scale: 2);
    await qaGuard(app, () async {
      await reach(app, 'setup-money-found-yes');
      await tapKey(app, 'setup-money-found-yes');
      await reach(app, 'setup-bills-open');
      await tapKey(app, 'setup-bills-open');
      await reach(app, 'setup-bill-family-day');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  test('a bill typed on Recurring is the one setup shows', () {
    const o = RecOverride(
      key: 'x',
      manual: true,
      name: 'Flat',
      amountMinor: 1,
      cadence: 'monthly',
      nextOn: CalDate(2026, 12, 1),
      categoryId: 'rent',
    );
    expect(typedBillFor('rent', const [o]), o);
    expect(typedBillFor('family', const [o]), isNull);
  });
}
