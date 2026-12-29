import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/models.dart' show SpendCategory;
import 'package:pulse/data/plan_currency_service.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/salary_sorter.dart';
import 'package:pulse/data/setup_prefill.dart';
import 'package:pulse/features/auth/session.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';
import 'plan_seed.dart';

/// Synthetic only. A home currency switch converts budgets, goals and salary
/// after one confirm (#631), through the real app: Settings, the confirm
/// sheet, then the Budget tab, Goals, Settings > Money and Salary day. The
/// app's own price book is the bundled one (AED 0.0425 per rupee), saved
/// 1 Nov, so the sheet says the rate may be out of date.
void main() {
  Future<QaApp> launch(
    WidgetTester tester, {
    required KvStore kv,
    PulseDatabase? db,
    Future<void> Function(PulseDatabase db)? seed,
    String location = '/settings/look',
    bool dark = false,
    double textScale = 1,
    bool inSetup = false,
  }) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 23, 19);
    addTearDown(() => AppClock.source = prev);
    return launchApp(
      tester,
      data: QaData.empty,
      location: location,
      dark: dark,
      textScale: textScale,
      seed: db == null ? (seed ?? (d) => seedPlans(d, kv: kv)) : null,
      demo: db == null ? null : () async => db,
      // Setup runs for a person who just finished the intro.
      session: inSetup
          ? SessionController(
              onboarded: true,
              requireSignIn: false,
              store: MemoryKvStore(),
            )
          : null,
      overrides: [
        kvStoreProvider.overrideWithValue(kv),
        detectedSalaryProvider.overrideWith((ref) async => null),
      ],
    );
  }

  PulseDatabase ledger(QaApp app) => app.container.read(localDatabaseProvider)!;

  Future<void> tapKey(QaApp app, String k, {int settle = 8}) async {
    final f = find.byKey(Key(k));
    await app.tester.ensureVisible(f);
    await app.settle(2);
    await app.tester.tap(f);
    await app.settle(settle);
  }

  Future<void> pick(QaApp app, String code) async {
    await app.go('/settings/look');
    await tapKey(app, 'settings_more_preferences');
    await tapKey(app, 'settings_currency_row');
    await tapKey(app, 'home-currency-option-$code', settle: 12);
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  /// A real AED 15,000 salary credit on the 1st, so Salary day shows the
  /// plan saved for December.
  Future<void> salaryLanded(QaApp app) async {
    await app.real(
      () => app.container
          .read(repositoryProvider)
          .addManualTransaction(
            merchant: 'Example Employer',
            amount: 15000,
            category: SpendCategory.salary,
            date: dubai(2026, 12, 1, 10),
          ),
    );
    app.container.invalidate(transactionsProvider);
    await app.settle(4);
  }

  /// [s] somewhere on [location], ignoring case (some headers show in
  /// capitals).
  Future<void> expectOnScreen(QaApp app, String location, String s) async {
    await app.go(location);
    final want = s.toLowerCase();
    expect(
      app.visibleText.any((t) => t.toLowerCase().contains(want)),
      isTrue,
      reason: '$location shows "$s"; on screen: ${app.visibleText.join(' | ')}',
    );
  }

  testWidgets('AED to INR: the sheet lists every figure old and new, and '
      'after Convert and switch Budget, Goals, salary and Salary day show '
      'the converted figures', (tester) async {
    final kv = MemoryKvStore();
    final app = await launch(tester, kv: kv);
    await qaGuard(app, () async {
      await salaryLanded(app);
      await expectOnScreen(app, '/budget', 'AED 1,600 left');
      await expectOnScreen(app, '/salary-plan', 'AED 15,000 landed 1 Dec');

      await pick(app, 'INR');
      expect(find.byKey(const Key('home-currency-convert-sheet')), findsOne);
      expect(find.text('Switch to rupees?'), findsOne);
      expect(find.text('AED 1 = ₹23.53'), findsOne);
      expect(find.text('Rate saved 1 Nov. It may be out of date.'), findsOne);
      for (final (key, before, after) in [
        ('limit|groceries', 'AED 1,600', '₹37,647'),
        ('limit|dining', 'AED 900', '₹21,176'),
        ('limit|rent', 'AED 6,250', '₹1,47,059'),
        ('cycle|travel', 'AED 30,000', '₹7,05,882'),
        ('goal|g_car|target', 'AED 60,000', '₹14,11,765'),
        ('goal|g_car|current', 'AED 18,000', '₹4,23,529.41'),
        ('goal|g_car|monthly', 'AED 3,000', '₹70,588'),
        ('goal|g_card|current', 'AED 8,000', '₹1,88,235.29'),
        ('salary', 'AED 15,000', '₹3,52,941'),
        ('splan|$month', 'AED 15,000', '₹3,52,941.18'),
      ]) {
        expect(text(tester, 'fx-before-$key'), before, reason: key);
        expect(text(tester, 'fx-after-$key'), after, reason: key);
      }
      expect(
        kv.data[HomeCurrencyController.storageKey],
        isNull,
        reason: 'nothing changes before the confirm',
      );

      await tapKey(app, 'home-currency-confirm', settle: 12);
      expect(kv.data[HomeCurrencyController.storageKey], 'INR');
      expect(text(tester, 'settings_currency_value'), '₹ INR');
      final journal = await app.real(
        () => PlanCurrencyService(ledger(app), kv).journal(),
      );
      expect(journal!.done, isTrue);

      await expectOnScreen(app, '/budget', '₹37,647 left');
      await expectOnScreen(app, '/budget', '₹0 spent of ₹2,05,882');
      expect(find.textContaining('AED'), findsNothing);
      await expectOnScreen(app, '/goals', '₹4,23,529 of ₹14,11,765');
      await expectOnScreen(app, '/goals', '₹1,88,235 left of ₹2,11,765');
      await expectOnScreen(app, '/goals', '₹70,588 set aside');
      await expectOnScreen(app, '/settings/money', '₹3,52,941 on the 1st');
      await expectOnScreen(app, '/salary-plan', '₹3,52,941 landed 1 Dec');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('Cancel leaves every figure and the currency as they were', (
    tester,
  ) async {
    final kv = MemoryKvStore();
    final app = await launch(tester, kv: kv);
    await qaGuard(app, () async {
      final before = await app.real(() => storedPlans(ledger(app), kv));
      await pick(app, 'INR');
      await tapKey(app, 'home-currency-cancel');
      expect(
        find.byKey(const Key('home-currency-convert-sheet')),
        findsNothing,
      );
      expect(kv.data[HomeCurrencyController.storageKey], isNull);
      expect(text(tester, 'settings_currency_value'), 'AED');
      expect(await app.real(() => storedPlans(ledger(app), kv)), before);
      expect(
        await app.real(() => ledger(app).setting(plansCurrencyKey)),
        isNull,
      );
      await expectOnScreen(app, '/budget', 'AED 1,600 left');
      await expectOnScreen(app, '/settings/money', 'AED 15,000 on the 1st');

      // Dragging the sheet away is a cancel too.
      await pick(app, 'INR');
      await tester.tapAt(const Offset(20, 40));
      await app.settle(8);
      expect(kv.data[HomeCurrencyController.storageKey], isNull);
      expect(await app.real(() => storedPlans(ledger(app), kv)), before);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('switching straight back the same day brings back the exact '
      'dirham figures', (tester) async {
    final kv = MemoryKvStore();
    final app = await launch(tester, kv: kv);
    await qaGuard(app, () async {
      final original = await app.real(() => storedPlans(ledger(app), kv));
      await pick(app, 'INR');
      await tapKey(app, 'home-currency-confirm', settle: 12);
      expect(kv.data[HomeCurrencyController.storageKey], 'INR');

      await pick(app, 'AED');
      expect(find.text('Switch to dirhams?'), findsOne);
      expect(find.text('₹100 = AED 4.25'), findsOne);
      expect(text(tester, 'fx-before-limit|groceries'), '₹37,647');
      expect(text(tester, 'fx-after-limit|groceries'), 'AED 1,600');
      expect(
        text(tester, 'home-currency-rounding'),
        contains('go back to exactly what they were'),
      );
      await tapKey(app, 'home-currency-confirm', settle: 12);
      expect(kv.data[HomeCurrencyController.storageKey], 'AED');
      final back = await app.real(() => storedPlans(ledger(app), kv));
      expect(
        {...back, 'salaryPlans': null},
        {...original, 'salaryPlans': null},
      );
      final plans = SalaryPlans.fromJson(
        jsonDecode(back['salaryPlans']! as String),
      );
      expect(plans.currency, 'AED');
      expect(plans.plans[month]!.salaryMinor, 1500000);
      await expectOnScreen(app, '/budget', 'AED 1,600 left');
      await expectOnScreen(app, '/goals', 'AED 18,000 of AED 60,000');
      await expectOnScreen(app, '/settings/money', 'AED 15,000 on the 1st');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('an INR home converts its rupee plans to dirhams', (
    tester,
  ) async {
    // Same figures, typed in rupees by someone whose home is INR.
    final kv = MemoryKvStore()..data[HomeCurrencyController.storageKey] = 'INR';
    final app = await launch(tester, kv: kv);
    await qaGuard(app, () async {
      await expectOnScreen(app, '/budget', '₹1,600 left');
      await pick(app, 'AED');
      expect(find.text('Switch to dirhams?'), findsOne);
      expect(text(tester, 'fx-before-limit|groceries'), '₹1,600');
      expect(text(tester, 'fx-after-limit|groceries'), 'AED 68');
      expect(text(tester, 'fx-after-limit|rent'), 'AED 266');
      expect(text(tester, 'fx-after-salary'), 'AED 638');
      expect(
        text(tester, 'home-currency-rounding'),
        startsWith(
          'Budgets, goal amounts and salary are rounded to whole '
          'dirhams. Money already saved keeps its fils.',
        ),
      );
      await tapKey(app, 'home-currency-confirm', settle: 12);
      expect(kv.data[HomeCurrencyController.storageKey], 'AED');
      await expectOnScreen(app, '/budget', 'AED 68 left');
      await expectOnScreen(app, '/goals', 'AED 765 of AED 2,550');
      await expectOnScreen(app, '/settings/money', 'AED 638 on the 1st');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('stopped after converting, before the currency was saved: the '
      'next start finishes the switch and converts nothing twice', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('pulse631');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/ledger.sqlite');
    final store = MemoryKvStore();
    // The phone never keeps the new home currency: as if the app was killed
    // right after the conversion.
    final dying = _DropHomeWrites(store);

    Future<PulseDatabase> open() async {
      final db = PulseDatabase(NativeDatabase(file));
      await tester.runAsync(() async {
        await CatalogService(
          db: db,
          bundled: () async =>
              File('assets/catalog/cards.json').readAsStringSync(),
        ).loadBundled();
      });
      return db;
    }

    final first = await open();
    await tester.runAsync(() => seedPlans(first, kv: store));
    final app = await launch(tester, kv: dying, db: first);
    late Map<String, Object?> converted;
    await qaGuard(app, () async {
      await pick(app, 'INR');
      await tapKey(app, 'home-currency-confirm', settle: 12);
      expect(store.data[HomeCurrencyController.storageKey], isNull);
      converted = await app.real(() => storedPlans(first, store));
      expect((converted['limits']! as Map)['groceries|$month'], 3764700);
      final j = await app.real(
        () => PlanCurrencyService(first, store).journal(),
      );
      expect(j!.done, isFalse, reason: 'left open for the next start');
    });
    await shutDown(tester);

    final second = await open();
    final again = await launch(
      tester,
      kv: store,
      db: second,
      location: '/budget',
    );
    await qaGuard(again, () async {
      expect(store.data[HomeCurrencyController.storageKey], 'INR');
      expect(again.container.read(homeCurrencyProvider).code, 'INR');
      expect(
        await again.real(() => storedPlans(second, store)),
        converted,
        reason: 'converted exactly once',
      );
      final j = await again.real(
        () => PlanCurrencyService(second, store).journal(),
      );
      expect(j!.done, isTrue);
      await expectOnScreen(again, '/budget', '₹37,647 left');
      await expectOnScreen(again, '/settings/money', '₹3,52,941 on the 1st');
      // From INR the sheet starts at the converted rupee figures.
      await pick(again, 'AED');
      expect(text(tester, 'fx-before-limit|groceries'), '₹37,647');
      await tapKey(again, 'home-currency-cancel');
      expect(again.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  group('setup, back on the salary step after the budget one', () {
    Future<void> answerSalaryStep(QaApp app, WidgetTester tester) async {
      await tapKey(app, 'setup-step-salary');
      expect(find.byKey(const Key('setup-money-currency')), findsOne);
      await tapKey(app, 'home-currency-INR', settle: 2);
      await tester.enterText(
        find.byKey(const Key('setup-money-salary')),
        '400000',
      );
      await tester.enterText(
        find.byKey(const Key('setup-money-balance')),
        '50000',
      );
      await app.settle(2);
      await tester.tap(
        find
            .descendant(
              of: find.byKey(const Key('setup-money-calendar')),
              matching: find.text('1'),
            )
            .hitTestable()
            .first,
      );
      await app.settle(2);
      await tapKey(app, 'setup-money-save', settle: 12);
    }

    testWidgets('picking INR there converts the budgets and goals already '
        'made after one confirm; the salary is the one typed', (tester) async {
      final kv = MemoryKvStore();
      final app = await launch(
        tester,
        kv: kv,
        location: '/connect',
        inSetup: true,
      );
      await qaGuard(app, () async {
        await answerSalaryStep(app, tester);
        expect(find.byKey(const Key('home-currency-convert-sheet')), findsOne);
        expect(text(tester, 'fx-after-limit|groceries'), '₹37,647');
        expect(kv.data[HomeCurrencyController.storageKey], isNull);
        await tapKey(app, 'home-currency-confirm', settle: 12);
        expect(kv.data[HomeCurrencyController.storageKey], 'INR');
        final after = await app.real(() => storedPlans(ledger(app), kv));
        expect(
          (after['limits']! as Map)['groceries|$month'],
          3764700,
          reason: 'AED 1,600 converted, not relabelled ₹1,600',
        );
        expect((after['goals']! as Map)['g_car'], [
          141176500,
          28235294,
          7058800,
        ]);
        expect(
          (after['salary']! as Map)['amountMinor'],
          40000000,
          reason: 'the salary typed on the step, in rupees',
        );
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('Cancel there saves nothing and keeps the step open', (
      tester,
    ) async {
      final kv = MemoryKvStore();
      final app = await launch(
        tester,
        kv: kv,
        location: '/connect',
        inSetup: true,
      );
      await qaGuard(app, () async {
        final before = await app.real(() => storedPlans(ledger(app), kv));
        await answerSalaryStep(app, tester);
        await tapKey(app, 'home-currency-cancel');
        expect(kv.data[HomeCurrencyController.storageKey], isNull);
        expect(await app.real(() => storedPlans(ledger(app), kv)), before);
        expect(
          find.byKey(const Key('setup-money-save')),
          findsOne,
          reason: 'still on the step, Save can be tapped again',
        );
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  });

  for (final dark in [false, true]) {
    testWidgets('the sheet fits at 2x text${dark ? ' in dark' : ''}', (
      tester,
    ) async {
      final kv = MemoryKvStore();
      final app = await launch(tester, kv: kv, dark: dark, textScale: 2);
      await qaGuard(app, () async {
        await pick(app, 'INR');
        expect(find.byKey(const Key('home-currency-convert-sheet')), findsOne);
        await tester.scrollUntilVisible(
          find.byKey(const Key('home-currency-rounding')),
          200,
          scrollable: find.descendant(
            of: find.byKey(const Key('sheet_scroll')),
            matching: find.byType(Scrollable),
          ),
        );
        await app.settle(2);
        expect(
          find.byKey(const Key('home-currency-confirm')).hitTestable(),
          findsOne,
        );
        expect(app.errors.drain(), isEmpty);
        await tapKey(app, 'home-currency-confirm', settle: 12);
        expect(kv.data[HomeCurrencyController.storageKey], 'INR');
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  }
}

/// A phone that loses the home currency write (the app died first).
class _DropHomeWrites implements KvStore {
  _DropHomeWrites(this.inner);
  final KvStore inner;
  @override
  Future<String?> read(String key) => inner.read(key);
  @override
  Future<void> write(String key, String value) async {
    if (key == HomeCurrencyController.storageKey) {
      throw const FileSystemException('killed');
    }
    await inner.write(key, value);
  }

  @override
  Future<void> remove(String key) => inner.remove(key);
}
