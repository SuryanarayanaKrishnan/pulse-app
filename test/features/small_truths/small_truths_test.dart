import 'package:drift/drift.dart' show InsertMode, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/subscriptions.dart' show SubItem;
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/everything_found_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/data/setup_prefill.dart';
import 'package:pulse/features/auth/session.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';

/// Five small things the app said that were not true (#734). Synthetic only.
void main() {
  void clock(DateTime at) {
    AppClock.source = () => at;
    addTearDown(() => AppClock.source = DateTime.now);
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('the found line says which days it counts, at $scale', (
      tester,
    ) async {
      clock(dubai(2026, 12, 7, 12));
      Transaction tx(int i, DateTime at) => Transaction(
        id: 'f$i',
        merchant: 'Test Shop $i',
        amount: 20,
        category: SpendCategory.groceries,
        date: at,
        source: TxSource.sms,
        cardId: 'x',
        accountLabel: 'Test',
      );
      final kv = MemoryKvStore();
      await kv.write(foundSinceKey, '2026-12-01');
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/connect',
        size: const Size(375 * 3, 667 * 3),
        textScale: scale,
        overrides: [
          kvStoreProvider.overrideWithValue(kv),
          recurringTodayProvider.overrideWithValue(const CalDate(2026, 12, 7)),
          // Only payments 31 to 60 days old: the 60 day look.
          transactionsProvider.overrideWith(
            (ref) async => [
              tx(1, dubai(2026, 10, 20, 9)),
              tx(2, dubai(2026, 10, 25, 9)),
            ],
          ),
        ],
      );
      await app.settle(8);
      if (scale > 1) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -300));
        await app.settle(4);
      }
      final errors = app.errors.drain();
      app.errors.uninstall();
      expect(
        find.textContaining('2 payments in the last 60 days'),
        findsWidgets,
      );
      expect(errors, isEmpty);
      await shutDown(tester);
    });
  }

  testWidgets('bank money typed in setup is not called cash on hand', (
    tester,
  ) async {
    clock(dubai(2026, 12, 7, 19));
    final app = await launchApp(
      tester,
      data: QaData.empty,
      size: const Size(375 * 3, 667 * 3),
      session: SessionController(
        onboarded: true,
        requireSignIn: false,
        store: MemoryKvStore(),
      ),
      location: '/connect',
      overrides: [
        detectedSalaryProvider.overrideWith(
          (ref) async => const DetectedSalary(
            amountMinor: 1500000,
            day: 25,
            lastPaid: CalDate(2026, 11, 25),
            employer: 'Example Co',
          ),
        ),
        setupSubscriptionsProvider.overrideWith(
          (ref) async => const <SubItem>[],
        ),
      ],
    );
    Future<void> tapKey(String k, {int settle = 6}) async {
      await tester.ensureVisible(find.byKey(Key(k)));
      await app.settle(2);
      await tester.tap(find.byKey(Key(k)));
      await app.settle(settle);
    }

    await tapKey('setup-step-salary', settle: 8);
    await tapKey('setup-money-found-yes');
    await tester.dragUntilVisible(
      find.byKey(const Key('setup-money-balance')),
      find.byKey(const Key('setup-money-list')),
      const Offset(0, -80),
    );
    await tester.enterText(
      find.byKey(const Key('setup-money-balance')),
      '6000',
    );
    await tapKey('setup-money-save', settle: 10);
    final pot = (await app.real(
      () => app.container.read(bankAccountsProvider.future),
    )).single;
    app.errors
      ..drain()
      ..uninstall();
    expect(pot.balance, 6000);
    expect(pot.label, 'Bank and cash');
    await shutDown(tester);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('its page says you entered it, not on hand, at $scale', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/wealth-section/cash',
        size: const Size(375 * 3, 667 * 3),
        textScale: scale,
      );
      await app.real(
        () => app.container
            .read(repositoryProvider)
            .addBankAccount(
              bank: '',
              name: 'Bank and cash',
              kind: BankAccountKind.cash,
              balance: 6000,
            ),
      );
      app.container.invalidate(bankAccountsProvider);
      await app.settle(8);
      await tester.dragUntilVisible(
        find.text('Balance you entered'),
        find.byType(ListView).first,
        const Offset(0, -100),
      );
      final errors = app.errors.drain();
      app.errors.uninstall();
      expect(find.textContaining('n hand'), findsNothing);
      expect(find.text('Bank and cash'), findsWidgets);
      expect(errors, isEmpty);
      await shutDown(tester);
    });
  }

  Future<QaApp> wealth(WidgetTester tester, double scale) async {
    clock(DateTime(2026, 12, 11, 10));
    return launchApp(
      tester,
      data: QaData.empty,
      location: '/wealth',
      size: const Size(375 * 3, 667 * 3),
      textScale: scale,
    );
  }

  LocalPulseRepository repoOf(QaApp app) =>
      app.container.read(repositoryProvider) as LocalPulseRepository;

  Future<void> snapshot(LocalPulseRepository r, String day, int net) => r.db
      .into(r.db.netWorthSnapshots)
      .insert(
        NetWorthSnapshotsCompanion.insert(
          id: 's$day',
          snapshotDate: day,
          assetsMinor: net,
          liabilitiesMinor: 0,
          netWorthMinor: net,
        ),
        mode: InsertMode.insertOrReplace,
      );

  Future<void> reload(QaApp app) async {
    app.container
      ..invalidate(assetsProvider)
      ..invalidate(netWorthProvider);
    await app.settle(8);
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('worth 2,600 then 34,600 in the first month is not "No '
        'change", at $scale', (tester) async {
      final app = await wealth(tester, scale);
      final repo = repoOf(app);
      await app.real(() async {
        await repo.addBankAccount(
          bank: 'Test Bank',
          name: 'Current',
          kind: BankAccountKind.current,
          balance: 2600,
        );
        await repo.addAsset(
          name: 'Test deposit',
          kind: AssetKind.fixedDeposit,
          value: 32000,
        );
      });
      await reload(app);
      final errors = app.errors.drain();
      app.errors.uninstall();
      expect(find.text('No change this month'), findsNothing);
      expect(
        find.text('AED 34,600 added this month'),
        findsOneWidget,
        reason: '${app.visibleText}',
      );
      expect(errors, isEmpty);
      await shutDown(tester);
    });
  }

  testWidgets('a holding added this month is "added", not a gain', (
    tester,
  ) async {
    final app = await wealth(tester, 1);
    final repo = repoOf(app);
    await app.real(() async {
      final a = await repo.addBankAccount(
        bank: 'Test Bank',
        name: 'Current',
        kind: BankAccountKind.current,
        balance: 2600,
      );
      await (repo.db.update(
        repo.db.accounts,
      )..where((x) => x.id.equals(a.id))).write(
        AccountsCompanion(createdAt: Value(DateTime.utc(2026, 11, 3))),
      );
      await snapshot(repo, '2026-11-20', 260000);
      await repo.addAsset(
        name: 'Test deposit',
        kind: AssetKind.fixedDeposit,
        value: 32000,
      );
    });
    await reload(app);
    app.errors.uninstall();
    expect(find.text('AED 32,000 added this month'), findsOneWidget);
    expect(find.textContaining('% this month'), findsNothing);
    await shutDown(tester);
  });
}
