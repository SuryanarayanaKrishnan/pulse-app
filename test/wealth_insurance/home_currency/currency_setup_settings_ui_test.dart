import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/currency_prefix.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/setup_prefill.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/settings/home_currency_picker.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';

/// Synthetic only. Picking the home currency (#578), through the real app:
/// at setup before the money questions, and later in Settings, where a
/// change asks once and then works every total out again.
void main() {
  const key = HomeCurrencyController.storageKey;

  Future<QaApp> launch(
    WidgetTester tester, {
    required MemoryKvStore kv,
    required String location,
    HomeCurrency suggestion = HomeCurrency.aed,
    bool dark = false,
    double textScale = 1,
    void Function()? onNetWorth,
  }) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 7, 19);
    addTearDown(() => AppClock.source = prev);
    return launchApp(
      tester,
      data: QaData.empty,
      location: location,
      dark: dark,
      textScale: textScale,
      // Setup runs for a person who just finished the intro; everywhere
      // else the person is set up already.
      session: location == '/connect'
          ? SessionController(
              onboarded: true,
              requireSignIn: false,
              store: MemoryKvStore(),
            )
          : null,
      overrides: [
        kvStoreProvider.overrideWithValue(kv),
        homeCurrencySuggestionProvider.overrideWithValue(suggestion),
        detectedSalaryProvider.overrideWith((ref) async => null),
        if (onNetWorth != null)
          netWorthProvider.overrideWith((ref) {
            onNetWorth();
            return ref.watch(repositoryProvider).netWorth();
          }),
      ],
    );
  }

  Future<void> tapKey(QaApp app, String k, {int settle = 6}) async {
    final f = find.byKey(Key(k));
    await app.tester.ensureVisible(f);
    await app.settle(2);
    await app.tester.tap(f);
    await app.settle(settle);
  }

  Future<void> openSalaryStep(QaApp app) async {
    await tapKey(app, 'setup-step-salary', settle: 8);
    expect(find.byKey(const Key('setup-money-currency')), findsOneWidget);
  }

  bool selected(WidgetTester tester, String code) => tester
      .widget<ChoiceChip>(find.byKey(Key('home-currency-$code')))
      .selected;

  List<String> prefixes(WidgetTester tester) => [
    for (final p in tester.widgetList<CurrencyPrefix>(
      find.byType(CurrencyPrefix),
    ))
      p.currency,
  ];

  String settingValue(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const Key('settings_currency_value')))
      .data!;

  Future<void> openPreferences(QaApp app) async {
    await tapKey(app, 'settings_more_preferences');
    expect(find.byKey(const Key('settings_currency_row')), findsOneWidget);
  }

  group('setup', () {
    testWidgets('picks INR, saves it, and it is still INR after a restart', (
      tester,
    ) async {
      final kv = MemoryKvStore();
      final app = await launch(tester, kv: kv, location: '/connect');
      await qaGuard(app, () async {
        await openSalaryStep(app);
        // Default for everyone: AED, and amounts typed in AED.
        expect(selected(tester, 'AED'), isTrue);
        expect(selected(tester, 'INR'), isFalse);
        expect(prefixes(tester), everyElement('AED'));

        await tapKey(app, 'home-currency-INR', settle: 2);
        expect(selected(tester, 'INR'), isTrue);
        expect(
          prefixes(tester),
          everyElement('₹'),
          reason: 'salary and opening balance are typed in rupees',
        );
        expect(kv.data[key], isNull, reason: 'nothing saved before Save');

        await tester.enterText(
          find.byKey(const Key('setup-money-salary')),
          '150000',
        );
        await tester.enterText(
          find.byKey(const Key('setup-money-balance')),
          '60000',
        );
        await app.settle(2);
        await tester.tap(find.byTooltip('Previous month'));
        await app.settle(4);
        await tester.tap(
          find
              .descendant(
                of: find.byKey(const Key('setup-money-calendar')),
                matching: find.text('25'),
              )
              .hitTestable()
              .first,
        );
        await app.settle(2);
        await tapKey(app, 'setup-money-save', settle: 10);

        expect(kv.data[key], 'INR');
        expect(app.container.read(homeCurrencyProvider), HomeCurrency.inr);
        final pot = (await app.real(
          () => app.container.read(bankAccountsProvider.future),
        )).where((a) => a.kind == BankAccountKind.cash);
        expect(pot, isNotEmpty, reason: 'the opening balance was kept');
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);

      // Restart: a new app on the same phone storage.
      final again = await launch(tester, kv: kv, location: '/settings/look');
      await qaGuard(again, () async {
        await openPreferences(again);
        expect(settingValue(tester), '₹ INR');
        expect(again.container.read(homeCurrencyProvider), HomeCurrency.inr);
        expect(again.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('a phone on India time starts on INR', (tester) async {
      final app = await launch(
        tester,
        kv: MemoryKvStore(),
        location: '/connect',
        suggestion: HomeCurrency.inr,
      );
      await qaGuard(app, () async {
        await openSalaryStep(app);
        expect(selected(tester, 'INR'), isTrue);
        expect(prefixes(tester), everyElement('₹'));
      });
      await shutDown(tester);
    });

    testWidgets('a pick already saved wins over the suggestion', (
      tester,
    ) async {
      final kv = MemoryKvStore()..data[key] = 'AED';
      final app = await launch(
        tester,
        kv: kv,
        location: '/connect',
        suggestion: HomeCurrency.inr,
      );
      await qaGuard(app, () async {
        await openSalaryStep(app);
        expect(selected(tester, 'AED'), isTrue);
      });
      await shutDown(tester);
    });
  });

  group('settings', () {
    testWidgets('AED to INR and back, each asked once, totals worked out '
        'again', (tester) async {
      final kv = MemoryKvStore();
      var netWorthRuns = 0;
      final app = await launch(
        tester,
        kv: kv,
        location: '/settings/look',
        onNetWorth: () => netWorthRuns++,
      );
      await qaGuard(app, () async {
        await openPreferences(app);
        expect(settingValue(tester), 'AED', reason: 'no change until a pick');
        await app.real(() => app.container.read(netWorthProvider.future));
        final before = netWorthRuns;

        await tapKey(app, 'settings_currency_row');
        await tapKey(app, 'home-currency-option-INR');
        expect(
          find.text(
            'Totals will show in ₹. Your payments keep their own currency.',
          ),
          findsOneWidget,
        );
        expect(kv.data[key], isNull, reason: 'not before the confirm');
        await tapKey(app, 'home-currency-confirm');
        expect(settingValue(tester), '₹ INR');
        expect(kv.data[key], 'INR');
        expect(app.container.read(homeMoneyProvider).code, 'INR');
        await app.real(() => app.container.read(netWorthProvider.future));
        expect(netWorthRuns, greaterThan(before), reason: 'totals recomputed');

        await tapKey(app, 'settings_currency_row');
        await tapKey(app, 'home-currency-option-AED');
        expect(
          find.text(
            'Totals will show in AED. Your payments keep their own currency.',
          ),
          findsOneWidget,
        );
        await tapKey(app, 'home-currency-confirm');
        expect(settingValue(tester), 'AED');
        expect(kv.data[key], 'AED');
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('Cancel leaves it as it was', (tester) async {
      final kv = MemoryKvStore();
      final app = await launch(tester, kv: kv, location: '/settings/look');
      await qaGuard(app, () async {
        await openPreferences(app);
        await tapKey(app, 'settings_currency_row');
        await tapKey(app, 'home-currency-option-INR');
        await tapKey(app, 'home-currency-cancel');
        expect(settingValue(tester), 'AED');
        expect(kv.data[key], isNull);
        expect(app.container.read(homeCurrencyProvider), HomeCurrency.aed);

        // Picking the one already set asks nothing.
        await tapKey(app, 'settings_currency_row');
        await tapKey(app, 'home-currency-option-AED');
        expect(find.byKey(const Key('home-currency-confirm')), findsNothing);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  });

  group('2x text, no overflow', () {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('setup choice, $mode', (tester) async {
        final app = await launch(
          tester,
          kv: MemoryKvStore(),
          location: '/connect',
          dark: dark,
          textScale: 2,
        );
        await qaGuard(app, () async {
          await openSalaryStep(app);
          await tapKey(app, 'home-currency-INR', settle: 2);
          expect(selected(tester, 'INR'), isTrue);
          expect(app.errors.drain(), isEmpty);
        });
        await shutDown(tester);
      });

      testWidgets('Settings row, sheet and question, $mode', (tester) async {
        final app = await launch(
          tester,
          kv: MemoryKvStore(),
          location: '/settings/look',
          dark: dark,
          textScale: 2,
        );
        await qaGuard(app, () async {
          await openPreferences(app);
          await tapKey(app, 'settings_currency_row');
          expect(
            find.byKey(const Key('home-currency-option-INR')),
            findsOneWidget,
          );
          await tapKey(app, 'home-currency-option-INR');
          expect(
            find.byKey(const Key('home-currency-confirm')),
            findsOneWidget,
          );
          await tapKey(app, 'home-currency-confirm');
          expect(settingValue(tester), '₹ INR');
          expect(app.errors.drain(), isEmpty);
        });
        await shutDown(tester);
      });
    }
  });
}
